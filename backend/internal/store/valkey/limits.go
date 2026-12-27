// Package valkey keeps the counts of the sign-in and mail limits in Valkey, so
// that they outlast the server's process.
package valkey

import (
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	_ "embed"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"fmt"
	"log/slog"
	"strconv"
	"strings"
	"sync"
	"time"

	driver "github.com/valkey-io/valkey-go"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Prefix starts every key the server writes.
const Prefix = "homeganizr:limits:"

const (
	// defaultTimeout is how long one call may take: a sign-in must not wait for
	// a slow Valkey.
	defaultTimeout = 250 * time.Millisecond
	// defaultRetryEvery is how long the server leaves a Valkey that failed
	// alone before one request tries it again.
	defaultRetryEvery = 5 * time.Second
	// defaultRoom is how many counts each group holds at most, as the server's
	// memory does (service, maxCounters).
	defaultRoom = 100_000
)

// ErrAway is a call not made, because Valkey failed a moment ago.
var ErrAway = errors.New("valkey is away")

var errReply = errors.New("valkey gave an unexpected reply")

//go:embed count_try.lua
var countTryScript string

//go:embed settle_try.lua
var settleTryScript string

//go:embed count_request.lua
var countRequestScript string

//go:embed give_back_request.lua
var giveBackRequestScript string

var (
	countTry        = driver.NewLuaScript(countTryScript)
	settleTry       = driver.NewLuaScript(settleTryScript)
	countRequest    = driver.NewLuaScript(countRequestScript)
	giveBackRequest = driver.NewLuaScript(giveBackRequestScript)
)

// Options are what tests change. The zero value is what serve uses.
type Options struct {
	Prefix              string
	Timeout, RetryEvery time.Duration
	Room                int
}

// Limits is the store.LimitStore in Valkey. While Valkey cannot be reached
// every call returns an error at once, and one call each RetryEvery tries it
// again; it logs when Valkey goes and when it is back, not each failure.
//
// A key holds no email, address or token, only a keyed hash of it (see
// secretIn). The counts expire by themselves.
type Limits struct {
	client driver.Client
	opt    Options

	mu      sync.Mutex
	away    bool
	retryAt time.Time
	// secret is the key of the hashes; nil until it is read, and again once
	// Valkey has failed, since the one that comes back may hold another.
	secret []byte
}

var _ store.LimitStore = (*Limits)(nil)

// Open returns the counts kept in the Valkey at url. It fails only on a url it
// cannot read: a Valkey that does not answer is logged, and tried again later.
func Open(ctx context.Context, url string, opt Options) (*Limits, error) {
	if opt.Prefix == "" {
		opt.Prefix = Prefix
	}
	if opt.Timeout <= 0 {
		opt.Timeout = defaultTimeout
	}
	if opt.RetryEvery <= 0 {
		opt.RetryEvery = defaultRetryEvery
	}
	if opt.Room <= 0 {
		opt.Room = defaultRoom
	}
	cfg, err := driver.ParseURL(url)
	if err != nil {
		return nil, fmt.Errorf("read the valkey url: %w", err)
	}
	// One plain connection to one server, which is made again when needed. No
	// command is sent twice: a count would count twice.
	cfg.ForceSingleClient, cfg.DisableRetry, cfg.DisableCache = true, true, true
	cfg.Sentinel, cfg.PipelineMultiplex = driver.SentinelOption{}, -1
	cfg.Dialer.Timeout, cfg.ConnWriteTimeout = opt.Timeout, max(opt.Timeout, time.Second)
	cfg.ReadBufferEachConn, cfg.WriteBufferEachConn = 16<<10, 16<<10
	client, err := driver.NewClient(cfg)
	if client == nil {
		return nil, fmt.Errorf("open valkey: %w", err)
	}
	l := &Limits{client: client, opt: opt}
	if err := l.do(ctx, func(ctx context.Context) error {
		return client.Do(ctx, client.B().Ping().Build()).Error()
	}); err == nil {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "the sign-in and mail limits are counted in Valkey")
	}
	return l, nil
}

// Close ends the connection.
func (l *Limits) Close() { l.client.Close() }

// do makes one call. A request that ends does not end it: its try must be
// counted, or taken back, all the same.
func (l *Limits) do(ctx context.Context, call func(context.Context) error) error {
	probe, ok := l.enter()
	if !ok {
		return ErrAway
	}
	callCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), l.opt.Timeout)
	defer cancel()
	err := call(callCtx)
	l.leave(ctx, probe, err)
	return err
}

// enter tells whether a call may be made now, and whether it is the one that
// finds out if Valkey is back.
func (l *Limits) enter() (probe, ok bool) {
	l.mu.Lock()
	defer l.mu.Unlock()
	if !l.away {
		return false, true
	}
	if now := time.Now(); !now.Before(l.retryAt) {
		l.retryAt = now.Add(l.opt.RetryEvery)
		return true, true
	}
	return false, false
}

// leave notes how a call ended, and logs only a change. A call that was under
// way when Valkey went says nothing about its return.
func (l *Limits) leave(ctx context.Context, probe bool, err error) {
	l.mu.Lock()
	went, back := err != nil && !l.away, err == nil && l.away && probe
	switch {
	case err != nil:
		l.away, l.retryAt, l.secret = true, time.Now().Add(l.opt.RetryEvery), nil
	case back:
		l.away = false
	}
	l.mu.Unlock()
	log := observability.FromContext(ctx)
	if went {
		log.LogAttrs(ctx, slog.LevelWarn, "Valkey does not answer: the sign-in and mail limits are counted in memory until it is back", observability.Err(err))
	}
	if back {
		log.LogAttrs(ctx, slog.LevelInfo, "Valkey is back: the sign-in and mail limits are counted there again")
	}
}

// secretBytes is the length of the key of the hashes.
const secretBytes = 32

// secretIn returns the key of the hashes: random bytes that the first server
// leaves in Valkey, so that the hashes outlast the process and every server
// makes the same ones. Without it a stranger could work out which emails share
// a place (tryKey), and wear out a member's count with emails made up for that
// place, from fewer addresses than the member's own email takes.
func (l *Limits) secretIn(ctx context.Context) ([]byte, error) {
	l.mu.Lock()
	secret := l.secret
	l.mu.Unlock()
	if secret != nil {
		return secret, nil
	}
	secret = make([]byte, secretBytes)
	if _, err := rand.Read(secret); err != nil {
		return nil, fmt.Errorf("limits secret: %w", err)
	}
	// One step: of two servers that start together, the second takes the
	// first's.
	kept, err := l.client.Do(ctx, l.client.B().Set().Key(l.opt.Prefix+"secret").Value(hex.EncodeToString(secret)).Nx().Get().Build()).ToString()
	switch {
	case driver.IsValkeyNil(err): // there was none: it is ours
	case err != nil:
		return nil, err
	default:
		if secret, err = hex.DecodeString(kept); err != nil || len(secret) != secretBytes {
			return nil, errReply
		}
	}
	l.mu.Lock()
	l.secret = secret
	l.mu.Unlock()
	return secret, nil
}

func hash(secret []byte, value string) []byte {
	h := hmac.New(sha256.New, secret)
	h.Write([]byte(value))
	return h.Sum(nil)
}

// run runs a script on the keys that keysOf makes, and returns its reply.
func (l *Limits) run(ctx context.Context, script *driver.Lua, keysOf func(secret []byte) []string, args []string) (reply []string, err error) {
	err = l.do(ctx, func(ctx context.Context) error {
		secret, err := l.secretIn(ctx)
		if err != nil {
			return err
		}
		reply, err = script.Exec(ctx, l.client, keysOf(secret), args).AsStrSlice()
		if err == nil && len(reply) == 0 {
			err = errReply
		}
		return err
	})
	return reply, err
}

// exec runs a script whose reply says nothing.
func (l *Limits) exec(ctx context.Context, script *driver.Lua, keysOf func(secret []byte) []string, args []string) error {
	return l.do(ctx, func(ctx context.Context) error {
		secret, err := l.secretIn(ctx)
		if err != nil {
			return err
		}
		return script.Exec(ctx, l.client, keysOf(secret), args).Error()
	})
}

const triesGroup = "tries"

func (l *Limits) index(group string) string { return l.opt.Prefix + "index:" + group }

// tryKey is where a count of tries is. An email's is one of a fixed number of
// places, as in the server's memory (service, tryCounter).
func (l *Limits) tryKey(secret []byte, t store.TryLimit) string {
	sum := hash(secret, t.Value)
	value := hex.EncodeToString(sum)
	if t.Places > 0 {
		value = strconv.FormatUint(binary.BigEndian.Uint64(sum)%uint64(t.Places), 10)
	}
	return l.opt.Prefix + "tries:" + t.By + ":" + value
}

func (l *Limits) tryKeys(secret []byte, limits []store.TryLimit) []string {
	keys := make([]string, 0, len(limits)+1)
	for _, t := range limits {
		keys = append(keys, l.tryKey(secret, t))
	}
	return append(keys, l.index(triesGroup))
}

// CountTry implements store.LimitStore.
func (l *Limits) CountTry(ctx context.Context, now time.Time, ladder store.TryLadder, limits []store.TryLimit) ([]store.CountedTry, time.Duration, error) {
	args := []string{
		micros(now), microseconds(ladder.First), microseconds(ladder.Max), microseconds(ladder.ForgetAfter),
		strconv.Itoa(ladder.MaxLevel), strconv.Itoa(l.opt.Room),
	}
	for _, t := range limits {
		inIndex := "1"
		if t.Places > 0 {
			inIndex = "0"
		}
		args = append(args, strconv.Itoa(t.Threshold), microseconds(t.Window), inIndex)
	}
	reply, err := l.run(ctx, countTry, func(secret []byte) []string { return l.tryKeys(secret, limits) }, args)
	if err != nil {
		return nil, 0, err
	}
	switch {
	case reply[0] == "paused" && len(reply) == 2:
		wait, err := readMicroseconds(reply[1])
		return nil, wait, err
	case reply[0] != "counted" || len(reply) != 1+2*len(limits):
		return nil, 0, errReply
	}
	counted := make([]store.CountedTry, len(limits))
	for i := range counted {
		before, err := readTries(reply[1+2*i])
		if err != nil {
			return nil, 0, err
		}
		after, err := readTries(reply[2+2*i])
		if err != nil {
			return nil, 0, err
		}
		counted[i] = store.CountedTry{Before: before, After: after}
	}
	return counted, 0, nil
}

// SettleTry implements store.LimitStore.
func (l *Limits) SettleTry(ctx context.Context, settled []store.SettledTry) error {
	limits := make([]store.TryLimit, 0, len(settled))
	args := make([]string, 0, 3*len(settled))
	for _, s := range settled {
		what := "back"
		if s.Clear {
			what = "clear"
		}
		limits = append(limits, s.Limit)
		args = append(args, what, writeTries(s.Before), writeTries(s.After))
	}
	return l.exec(ctx, settleTry, func(secret []byte) []string { return l.tryKeys(secret, limits) }, args)
}

func (l *Limits) requestKeys(secret []byte, group string, limits []store.RequestLimit) []string {
	keys := make([]string, 0, len(limits)+1)
	for _, r := range limits {
		keys = append(keys, l.opt.Prefix+strings.Join([]string{
			"requests", group, r.Name, r.By, strconv.FormatInt(int64(r.Window/time.Second), 10), hex.EncodeToString(hash(secret, r.Value)),
		}, ":"))
	}
	return append(keys, l.index("requests:"+group))
}

// CountRequest implements store.LimitStore.
func (l *Limits) CountRequest(ctx context.Context, now time.Time, group string, limits []store.RequestLimit) ([]time.Time, int, time.Duration, error) {
	args := []string{micros(now), strconv.Itoa(l.opt.Room)}
	for _, r := range limits {
		args = append(args, strconv.Itoa(r.Max), microseconds(r.Window))
	}
	reply, err := l.run(ctx, countRequest, func(secret []byte) []string { return l.requestKeys(secret, group, limits) }, args)
	if err != nil {
		return nil, -1, 0, err
	}
	switch {
	case reply[0] == "refused" && len(reply) == 3:
		which, err := strconv.Atoi(reply[1])
		if err != nil || which < 1 || which > len(limits) {
			return nil, -1, 0, errReply
		}
		wait, err := readMicroseconds(reply[2])
		return nil, which - 1, wait, err
	case reply[0] != "counted" || len(reply) != 1+len(limits):
		return nil, -1, 0, errReply
	}
	windows := make([]time.Time, len(limits))
	for i := range windows {
		n, err := strconv.ParseInt(reply[1+i], 10, 64)
		if err != nil {
			return nil, -1, 0, errReply
		}
		windows[i] = time.UnixMicro(n)
	}
	return windows, -1, 0, nil
}

// GiveBackRequest implements store.LimitStore.
func (l *Limits) GiveBackRequest(ctx context.Context, group string, limits []store.RequestLimit, windows []time.Time) error {
	args := make([]string, len(windows))
	for i, start := range windows {
		args[i] = micros(start)
	}
	return l.exec(ctx, giveBackRequest, func(secret []byte) []string { return l.requestKeys(secret, group, limits) }, args)
}

func micros(t time.Time) string { return strconv.FormatInt(t.UnixMicro(), 10) }

func microseconds(d time.Duration) string { return strconv.FormatInt(d.Microseconds(), 10) }

func readMicroseconds(s string) (time.Duration, error) {
	n, err := strconv.ParseInt(s, 10, 64)
	if err != nil {
		return 0, errReply
	}
	return time.Duration(n) * time.Microsecond, nil
}

// writeTries is a count as the scripts read it: empty for none.
func writeTries(t store.Tries) string {
	if t == (store.Tries{}) {
		return ""
	}
	at := func(t *time.Time) string {
		if t == nil {
			return "0"
		}
		return micros(*t)
	}
	return strings.Join([]string{strconv.Itoa(t.Failures), strconv.Itoa(t.Level), at(t.CountingSince), at(t.LastFailureAt), at(t.BlockedUntil)}, ":")
}

func readTries(s string) (store.Tries, error) {
	if s == "" {
		return store.Tries{}, nil
	}
	fields := strings.Split(s, ":")
	if len(fields) != 5 {
		return store.Tries{}, errReply
	}
	var n [5]int64
	for i, field := range fields {
		var err error
		if n[i], err = strconv.ParseInt(field, 10, 64); err != nil {
			return store.Tries{}, errReply
		}
	}
	at := func(micros int64) *time.Time {
		if micros == 0 {
			return nil
		}
		t := time.UnixMicro(micros)
		return &t
	}
	return store.Tries{Failures: int(n[0]), Level: int(n[1]), CountingSince: at(n[2]), LastFailureAt: at(n[3]), BlockedUntil: at(n[4])}, nil
}

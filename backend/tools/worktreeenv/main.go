package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strings"
)

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt) //nolint:forbidigo // main creates the root context
	defer stop()
	cmd := "ensure"
	if len(os.Args) > 1 {
		cmd = os.Args[1]
	}
	if err := run(ctx, cmd); err != nil {
		fmt.Fprintln(os.Stderr, "worktree-env:", err)
		os.Exit(1)
	}
}

func git(ctx context.Context, args ...string) (string, error) {
	out, err := exec.CommandContext(ctx, "git", args...).Output()
	return strings.TrimSpace(string(out)), err
}

func resolve(p string) (string, error) {
	r, err := filepath.EvalSymlinks(p)
	if err != nil {
		return "", fmt.Errorf("resolve %s: %w", p, err)
	}
	return r, nil
}

func run(ctx context.Context, cmd string) error {
	gitDir, err := git(ctx, "rev-parse", "--path-format=absolute", "--git-dir")
	if err != nil {
		return err
	}
	commonDir, err := git(ctx, "rev-parse", "--path-format=absolute", "--git-common-dir")
	if err != nil {
		return err
	}
	if gitDir == commonDir {
		if cmd == "clean" {
			return errors.New("clean refuses to run in the main checkout (it would delete the shared development data)")
		}
		if cmd == "ensure" {
			fmt.Println("main checkout: default ports and Compose project kept")
		}
		return nil
	}
	top, err := git(ctx, "rev-parse", "--show-toplevel")
	if err != nil {
		return err
	}
	if top, err = resolve(top); err != nil {
		return err
	}
	envPath := filepath.Join(top, ".env")
	switch cmd {
	case "ensure":
		return doEnsure(ctx, top, envPath)
	case "guard", "clean":
		text, err := os.ReadFile(envPath)
		if err != nil && !os.IsNotExist(err) {
			return err
		}
		if cmd == "guard" {
			return guard(top, string(text), os.Getenv)
		}
		args, err := cleanArgs(top, string(text), os.Getenv)
		if err != nil {
			return err
		}
		fmt.Println("removing containers, network and volumes of compose project", args[2])
		c := exec.CommandContext(ctx, "docker", args...)
		c.Dir, c.Stdout, c.Stderr = top, os.Stdout, os.Stderr
		return c.Run()
	default:
		return fmt.Errorf("unknown subcommand %q (ensure, guard, clean)", cmd)
	}
}

func readOr(path string) ([]byte, bool, error) {
	b, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		return nil, false, nil
	}
	return b, err == nil, err
}

func doEnsure(ctx context.Context, top, envPath string) error {
	orig, ok, err := readOr(envPath)
	if err != nil {
		return err
	}
	if !ok {
		if orig, _, err = readOr(filepath.Join(top, ".env.example")); err != nil {
			return err
		}
	}
	reserved := reservedPorts(otherEnvs(ctx, top))
	text, disabled, generated, err := ensure(top, string(orig), reserved, func(p int) bool { return portBusy(ctx, p) })
	if err != nil {
		return err
	}
	if !ok || !bytes.Equal([]byte(text), orig) {
		if err := os.WriteFile(envPath, []byte(text), 0o600); err != nil {
			return err
		}
	}
	for _, d := range disabled {
		fmt.Println("commented out in .env (the worktree block owns it):", d)
	}
	_, v, _ := parseBlock(text)
	state := "kept"
	if generated {
		state = "written"
	}
	fmt.Printf("linked worktree: Compose project %s (block %s)\n", v[nameKey], state)
	fmt.Printf("  web       http://localhost:%s\n", v["WEB_PORT"])
	fmt.Printf("  backend   http://localhost:%s   metrics 127.0.0.1:%s\n", v["BACKEND_PORT"], v["METRICS_PORT"])
	fmt.Printf("  postgres  127.0.0.1:%s   valkey 127.0.0.1:%s\n", v["POSTGRES_PORT"], v["VALKEY_PORT"])
	fmt.Printf("  mailpit   http://localhost:%s   SMTP 127.0.0.1:%s\n", v["MAILPIT_WEB_PORT"], v["MAILPIT_SMTP_PORT"])
	fmt.Printf("  s3        127.0.0.1:%s\n", v["S3_PORT"])
	fmt.Printf("  e2e       http://localhost:%s   screenshots :%s\n", v["E2E_PORT"], v["SCREENSHOT_PORT"])
	return nil
}

// otherEnvs returns the .env content of every other worktree; a missing one is skipped.
func otherEnvs(ctx context.Context, top string) []string {
	out, err := git(ctx, "worktree", "list", "--porcelain")
	if err != nil {
		return nil
	}
	var envs []string
	for _, l := range strings.Split(out, "\n") {
		p, ok := strings.CutPrefix(l, "worktree ")
		if !ok {
			continue
		}
		if r, err := filepath.EvalSymlinks(p); err == nil {
			p = r
		}
		if p == top {
			continue
		}
		if b, err := os.ReadFile(filepath.Join(p, ".env")); err == nil {
			envs = append(envs, string(b))
		}
	}
	return envs
}

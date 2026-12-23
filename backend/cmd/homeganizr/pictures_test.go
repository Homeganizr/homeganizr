package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"image"
	"image/color"
	"image/jpeg"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/blob"
	"github.com/homeganizr/homeganizr/backend/internal/blob/blobtest"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/picture"
	"github.com/homeganizr/homeganizr/backend/internal/picture/picturetest"
)

// picturesIn makes the stack keep its pictures there.
func picturesIn(files blob.Store) stackOption { return func(w *wiring) { w.pictures = files } }

func placePicture(id uuid.UUID) string { return "/api/v1/places/" + id.String() + "/picture" }
func itemPicture(id uuid.UUID) string  { return itemPath(id) + "/picture" }
func picturePath(id uuid.UUID, size string) string {
	return "/api/v1/pictures/" + id.String() + "?size=" + size
}

const fileType = "application/octet-stream"

// send puts a file as the picture at target.
func (p placesAPI) send(t *testing.T, target string, file []byte, headers ...string) *httptest.ResponseRecorder {
	t.Helper()
	req := httptest.NewRequestWithContext(t.Context(), http.MethodPut, target, bytes.NewReader(file))
	req.Header.Set("Content-Type", fileType)
	if p.cookie != nil {
		req.Header.Set("Cookie", cookieHeader(p.cookie))
	}
	for i := 0; i+1 < len(headers); i += 2 {
		req.Header.Set(headers[i], headers[i+1])
	}
	rec := httptest.NewRecorder()
	p.s.public.ServeHTTP(rec, req)
	return rec
}

func (p placesAPI) setItem(t *testing.T, id uuid.UUID, file []byte) gen.Picture {
	t.Helper()
	item := decodeAs[gen.Item](t, p.send(t, itemPicture(id), file), http.StatusOK)
	require.Equal(t, id, item.Id)
	require.NotNil(t, item.Picture)
	return *item.Picture
}

func (p placesAPI) setPlace(t *testing.T, id uuid.UUID, file []byte) gen.Picture {
	t.Helper()
	place := decodeAs[gen.Place](t, p.send(t, placePicture(id), file), http.StatusOK)
	require.Equal(t, id, place.Id)
	require.NotNil(t, place.Picture)
	return *place.Picture
}

func (p placesAPI) read(t *testing.T, id uuid.UUID, size string, headers ...string) *httptest.ResponseRecorder {
	t.Helper()
	return p.do(t, http.MethodGet, picturePath(id, size), "", headers...)
}

// erase runs the clean-up once.
func (s appStack) erase(t *testing.T) {
	t.Helper()
	s.pictureEraser.RunOnce(observability.WithLogger(t.Context(), s.logger))
}

func decodedJPEG(t *testing.T, content []byte) image.Image {
	t.Helper()
	img, err := jpeg.Decode(bytes.NewReader(content))
	require.NoError(t, err)
	return img
}

func near(a, b color.Color) bool {
	ar, ag, ab, _ := a.RGBA()
	br, bg, bb, _ := b.RGBA()
	apart := func(x, y uint32) bool { return max(x, y)-min(x, y) < 0x3000 }
	return apart(ar, br) && apart(ag, bg) && apart(ab, bb)
}

func TestAPictureFromAddingToRemoving(t *testing.T) {
	t.Parallel()
	for _, kind := range blobtest.Kinds() {
		t.Run(kind.Name, func(t *testing.T) {
			t.Parallel()
			files := kind.Open(t)
			s := newAppStack(t, appConfig(testHTTPConfig()), picturesIn(files))
			api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
			home := api.home(t)
			garage := api.create(t, "Garage")
			drill := api.addItem(t, garage.Id, "Drill", "")
			assert.NotContains(t, api.do(t, http.MethodGet, "/api/v1/places", "").Body.String(), "picture", "absent, not null")

			// A phone's photo, held upright: its pixels lie on their side.
			photo := picturetest.Photo(t, 2400, 1200, 6)
			require.Contains(t, string(photo), picturetest.CameraMake)
			pic := api.setItem(t, drill.Id, photo)
			assert.Equal(t, []int{800, 1600}, []int{pic.Width, pic.Height})

			for size, want := range map[string]image.Point{"large": image.Pt(800, 1600), "small": image.Pt(160, 320)} {
				rec := api.read(t, pic.Id, size)
				require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
				content := rec.Body.Bytes()
				img := decodedJPEG(t, content)
				assert.Equal(t, want, img.Bounds().Size(), size)
				// The orientation says the first row is the right side.
				source := picturetest.Corners(2400, 1200)
				assert.True(t, near(source.At(10, 10), img.At(want.X-5, 5)), "%s: the pixels are turned", size)
				assert.True(t, near(source.At(10, 1190), img.At(5, 5)), "%s: the pixels are turned", size)
				for _, private := range []string{"Exif", "GPS", "ICC_PROFILE", "http://ns.adobe.com", picturetest.CameraMake, picturetest.Comment} {
					assert.NotContains(t, string(content), private, size)
				}
				header := rec.Header()
				assert.Equal(t, "image/jpeg", header.Get("Content-Type"))
				assert.Equal(t, "nosniff", header.Get("X-Content-Type-Options"))
				assert.Equal(t, "private, no-cache", header.Get("Cache-Control"))
				assert.Equal(t, "default-src 'none'; sandbox", header.Get("Content-Security-Policy"))
				assert.Equal(t, "same-origin", header.Get("Cross-Origin-Resource-Policy"))
				assert.Equal(t, `inline; filename="picture.jpg"`, header.Get("Content-Disposition"))
				require.NotEmpty(t, header.Get("ETag"))
				again := api.read(t, pic.Id, size, "If-None-Match", `"x", W/`+header.Get("ETag"))
				assert.Equal(t, http.StatusNotModified, again.Code)
				assert.Empty(t, again.Body.String())
				assert.Equal(t, "private, no-cache", again.Header().Get("Cache-Control"))
				assert.Equal(t, http.StatusOK, api.read(t, pic.Id, size, "If-None-Match", `"other"`).Code)
			}
			assert.Equal(t, api.read(t, pic.Id, "large").Body.Bytes(), api.do(t, http.MethodGet, "/api/v1/pictures/"+pic.Id.String(), "").Body.Bytes(), "large when nothing is said")
			requireRefusal(t, api.read(t, pic.Id, "original"), http.StatusBadRequest, "invalid_request")

			// Everything that shows the item or the place says so.
			homePic, garagePic := api.setPlace(t, home, picturetest.JPEG(t, 64, 32)), api.setPlace(t, garage.Id, picturetest.PNG(t, picturetest.Corners(40, 40)))
			assert.Equal(t, gen.Picture{Id: homePic.Id, Width: 64, Height: 32}, homePic, "a small picture is not made larger")
			tree := api.tree(t)
			assert.Equal(t, &homePic, tree[0].Picture)
			assert.Equal(t, &garagePic, tree[1].Picture)
			assert.Equal(t, &garagePic, decodeAs[gen.Place](t, api.do(t, http.MethodPatch, "/api/v1/places/"+garage.Id.String(), `{"name":"Workshop"}`), http.StatusOK).Picture)
			shed := api.create(t, "Shed")
			moved := decodeAs[gen.Place](t, api.move(t, garage.Id, shed.Id), http.StatusOK)
			assert.Equal(t, &garagePic, moved.Picture)
			list := decodeAs[gen.Items](t, api.do(t, http.MethodGet, "/api/v1/places/"+garage.Id.String()+"/items", ""), http.StatusOK)
			assert.Equal(t, &pic, list.Items[0].Picture)
			for _, rec := range []*httptest.ResponseRecorder{
				api.do(t, http.MethodGet, itemPath(drill.Id), ""),
				api.do(t, http.MethodPatch, itemPath(drill.Id), `{"quantity":1}`),
				api.do(t, http.MethodPatch, itemPath(drill.Id), `{}`),
				api.count(t, drill.Id, 1),
				api.moveItem(t, drill.Id, home),
				api.moveItem(t, drill.Id, home),
			} {
				assert.Equal(t, &pic, decodeAs[gen.Item](t, rec, http.StatusOK).Picture)
			}

			// A new picture has another address, and the old one is gone.
			s.erase(t)
			require.Len(t, files.Names(t), 6)
			next := api.setItem(t, drill.Id, picturetest.LossyWebP())
			require.NotEqual(t, pic.Id, next.Id)
			requireRefusal(t, api.read(t, pic.Id, "large"), http.StatusNotFound, "picture_not_found")
			requireRefusal(t, api.read(t, pic.Id, "large", "If-None-Match", `"`+pic.Id.String()+`-large"`), http.StatusNotFound, "picture_not_found")
			assert.Equal(t, http.StatusOK, api.read(t, next.Id, "small").Code)
			s.erase(t)
			assert.Len(t, files.Names(t), 6, "the files of the replaced one are erased")

			for range 2 { // none to remove is no error
				require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, itemPicture(drill.Id), "").Code)
			}
			require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, placePicture(home), "").Code)
			requireRefusal(t, api.read(t, next.Id, "small"), http.StatusNotFound, "picture_not_found")
			assert.Nil(t, decodeAs[gen.Item](t, api.do(t, http.MethodGet, itemPath(drill.Id), ""), http.StatusOK).Picture)
			s.erase(t)
			assert.Len(t, files.Names(t), 2)

			// The picture of what is deleted goes too.
			api.setItem(t, drill.Id, picturetest.JPEG(t, 16, 16))
			require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, itemPath(drill.Id), "").Code)
			require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, "/api/v1/places/"+garage.Id.String(), "").Code)
			requireRefusal(t, api.read(t, garagePic.Id, "small"), http.StatusNotFound, "picture_not_found")
			s.erase(t)
			assert.Empty(t, files.Names(t))
			assert.Zero(t, s.rows(t, "picture_erasures"))
			assert.NotContains(t, s.logs.Text(), "Drill")
		})
	}
}

func TestFilesThatAreNoPicture(t *testing.T) {
	t.Parallel()
	files := &blobtest.Faulty{Store: blobtest.Disk(t)}
	s := newAppStack(t, appConfig(testHTTPConfig()), picturesIn(files))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "fr")}
	item := api.addItem(t, api.home(t), "Drill", "")
	photo := picturetest.Photo(t, 400, 300, 1)
	atLimit := append(bytes.Clone(photo), make([]byte, picture.MaxBytes-len(photo))...)

	for name, tc := range map[string]struct {
		file   []byte
		status int
		code   string
		id     i18n.MessageID
	}{
		"HTML called a JPEG":       {[]byte("<!DOCTYPE html><script>alert(1)</script>"), 422, "unsupported_picture", i18n.ErrorUnsupportedPicture},
		"an SVG":                   {[]byte(`<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>`), 422, "unsupported_picture", i18n.ErrorUnsupportedPicture},
		"a GIF":                    {picturetest.GIF(t), 422, "unsupported_picture", i18n.ErrorUnsupportedPicture},
		"a WebP that moves":        {picturetest.AnimatedWebP(), 422, "unsupported_picture", i18n.ErrorUnsupportedPicture},
		"nothing":                  {nil, 422, "unsupported_picture", i18n.ErrorUnsupportedPicture},
		"a truncated JPEG":         {photo[:len(photo)/2], 422, "unreadable_picture", i18n.ErrorUnreadablePicture},
		"10,000,000 bytes and 1":   {append(bytes.Clone(atLimit), 0), 413, "payload_too_large", i18n.ErrorPayloadTooLargePicture},
		"enormous dimensions":      {picturetest.HugePNG(100_000, 100_000), 422, "picture_too_many_pixels", i18n.ErrorPictureTooManyPixels},
		"dimensions that overflow": {picturetest.HugePNG(1<<31-1, 1<<31-1), 422, "picture_too_many_pixels", i18n.ErrorPictureTooManyPixels},
		"more memory than its pixels say": {picturetest.FlatJPEG(picturetest.Flat{Width: 6000, Height: 6000, Sampling: []byte{0x11, 0x11, 0x11}, Progressive: true}),
			422, "picture_too_many_pixels", i18n.ErrorPictureTooManyPixels},
	} {
		e := requireRefusal(t, api.send(t, itemPicture(item.Id), tc.file, "Accept-Language", "fr"), tc.status, tc.code)
		assert.Equal(t, i18n.Render(i18n.French, tc.id, nil), e.Message, name)
	}
	for _, contentType := range []string{"image/jpeg", "application/json", "multipart/form-data; boundary=x", "text/plain", ""} {
		requireRefusal(t, api.send(t, itemPicture(item.Id), photo, "Content-Type", contentType), http.StatusUnsupportedMediaType, "unsupported_media_type")
	}
	assert.Empty(t, files.Written(), "nothing reached the storage")
	assert.Zero(t, s.rows(t, "pictures"))
	assert.Zero(t, s.rows(t, "picture_erasures"))
	assert.Nil(t, decodeAs[gen.Item](t, api.do(t, http.MethodGet, itemPath(item.Id), ""), http.StatusOK).Picture)
	assert.NotContains(t, s.logs.Text(), "alert(1)")

	missing := uuid.New()
	requireRefusal(t, api.send(t, itemPicture(missing), photo), http.StatusNotFound, "item_not_found")
	requireRefusal(t, api.send(t, placePicture(missing), photo), http.StatusNotFound, "place_not_found")
	requireRefusal(t, api.do(t, http.MethodDelete, itemPicture(missing), ""), http.StatusNotFound, "item_not_found")
	requireRefusal(t, api.do(t, http.MethodDelete, placePicture(missing), ""), http.StatusNotFound, "place_not_found")

	require.Equal(t, http.StatusOK, api.send(t, itemPicture(item.Id), atLimit).Code, "10,000,000 bytes are accepted")
}

func TestOneHouseholdCannotReachAnothersPictures(t *testing.T) {
	t.Parallel()
	files := blobtest.Disk(t)
	cfg := appConfig(testHTTPConfig())
	cfg.HTTP.MaxBodyBytes = 1 << 20
	s := newAppStack(t, cfg, picturesIn(files))
	ada := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	beaCookie := s.createHousehold(t, "bea@example.com", "en")
	bea, nobody := placesAPI{s, beaCookie}, placesAPI{s: s}
	home := ada.home(t)
	item := ada.addItem(t, home, "Drill", "")
	photo := picturetest.JPEG(t, 32, 32)
	ofItem, ofPlace := ada.setItem(t, item.Id, photo), ada.setPlace(t, home, photo)
	tag := `"` + ofItem.Id.String() + `-large"`

	missing := requireRefusal(t, bea.read(t, uuid.New(), "large"), http.StatusNotFound, "picture_not_found")
	for _, id := range []uuid.UUID{ofItem.Id, ofPlace.Id} {
		for _, size := range []string{"large", "small"} {
			assert.Equal(t, missing, requireRefusal(t, bea.read(t, id, size), http.StatusNotFound, "picture_not_found"), "as one that does not exist")
			requireRefusal(t, s.call(t, http.MethodGet, picturePath(id, size), ""), http.StatusUnauthorized, "not_signed_in")
		}
	}
	assert.Equal(t, missing, requireRefusal(t, bea.read(t, ofItem.Id, "large", "If-None-Match", tag), http.StatusNotFound, "picture_not_found"))
	requireRefusal(t, s.call(t, http.MethodGet, picturePath(ofItem.Id, "large"), "", "If-None-Match", tag), http.StatusUnauthorized, "not_signed_in")
	for _, target := range []struct{ path, code string }{{itemPicture(item.Id), "item_not_found"}, {placePicture(home), "place_not_found"}} {
		requireRefusal(t, bea.send(t, target.path, photo), http.StatusNotFound, target.code)
		requireRefusal(t, bea.do(t, http.MethodDelete, target.path, ""), http.StatusNotFound, target.code)
		requireRefusal(t, nobody.send(t, target.path, photo), http.StatusUnauthorized, "not_signed_in")
		requireRefusal(t, s.call(t, http.MethodDelete, target.path, ""), http.StatusUnauthorized, "not_signed_in")
	}

	// Nor with a token: over HTTP a token opens nothing, not even its own
	// household's pictures; as a tool, the other household's things do not exist.
	base := s.served(t)
	beaToken := agentsAPI{s, beaCookie}.create(t, `{"name":"bot","access":"read_write"}`).Secret
	adaToken := agentsAPI{s, ada.cookie}.create(t, `{"name":"bot","access":"read_write"}`).Secret
	for _, token := range []string{beaToken, adaToken} {
		requireRefusal(t, s.call(t, http.MethodGet, picturePath(ofItem.Id, "large"), "", "Authorization", "Bearer "+token), http.StatusUnauthorized, "not_signed_in")
	}
	session := agent(t, base, beaToken)
	encoded := base64.StdEncoding.EncodeToString(photo)
	assert.Equal(t, "item_not_found", toolCode(t, session, "set_item_picture", map[string]any{"itemId": item.Id, "body": encoded}))
	assert.Equal(t, "item_not_found", toolCode(t, session, "remove_item_picture", map[string]any{"itemId": item.Id}))
	assert.Equal(t, "place_not_found", toolCode(t, session, "set_place_picture", map[string]any{"placeId": home, "body": encoded}))
	assert.Equal(t, "place_not_found", toolCode(t, session, "remove_place_picture", map[string]any{"placeId": home}))

	// The web app's own fallback never serves a stored file.
	for _, name := range files.Names(t) {
		for _, path := range []string{"/" + name, "/pictures/" + name, "/data/pictures/" + name, "/api/v1/pictures/" + name} {
			assert.NotEqual(t, http.StatusOK, ada.do(t, http.MethodGet, path, "").Code, path)
		}
	}
	assert.Equal(t, http.StatusOK, ada.read(t, ofItem.Id, "large").Code, "untouched")
	assert.Equal(t, http.StatusOK, ada.read(t, ofPlace.Id, "large").Code, "untouched")
	assert.Len(t, files.Names(t), 4)

	// Signed out, the same browser gets nothing, not even "you have it".
	require.Equal(t, http.StatusNoContent, ada.do(t, http.MethodDelete, "/api/v1/session", "").Code)
	requireRefusal(t, ada.read(t, ofItem.Id, "large", "If-None-Match", tag), http.StatusUnauthorized, "not_signed_in")
}

func TestPicturesAreCappedPerHousehold(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.Pictures.MaxPerHousehold = 2
	files := blobtest.Disk(t)
	s := newAppStack(t, cfg, picturesIn(files))
	ada := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	bea := placesAPI{s, s.createHousehold(t, "bea@example.com", "en")}
	home := ada.home(t)
	one, two := ada.addItem(t, home, "One", ""), ada.addItem(t, home, "Two", "")
	photo := picturetest.JPEG(t, 16, 16)
	ada.setPlace(t, home, photo)
	ada.setItem(t, one.Id, photo)
	e := requireRefusal(t, ada.send(t, itemPicture(two.Id), photo), http.StatusConflict, "too_many_pictures")
	assert.Equal(t, i18n.Render(i18n.English, i18n.ErrorTooManyPictures, i18n.Data{"Max": 2}), e.Message)
	ada.setItem(t, one.Id, photo) // replacing one is no more
	bea.setPlace(t, bea.home(t), photo)
	require.Equal(t, http.StatusNoContent, ada.do(t, http.MethodDelete, itemPicture(one.Id), "").Code)
	ada.setItem(t, two.Id, photo)
	s.erase(t)
	assert.Len(t, files.Names(t), 6)
}

// The ceiling holds for pictures that are added at the same moment, which all
// found room before their files arrived.
func TestTheCeilingHoldsForPicturesAddedAtOnce(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.Pictures.MaxPerHousehold = 2
	files := &meeting{Store: blobtest.Disk(t), all: make(chan struct{})}
	files.missing.Store(3)
	s := newAppStack(t, cfg, picturesIn(files))
	ada := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home, photo := ada.home(t), picturetest.JPEG(t, 16, 16)
	statuses := make(chan int, 3)
	for n := range 3 {
		target := itemPicture(ada.addItem(t, home, fmt.Sprintf("Item %d", n), "").Id)
		go func() { statuses <- ada.send(t, target, photo).Code }()
	}
	got := []int{<-statuses, <-statuses, <-statuses}
	assert.ElementsMatch(t, []int{http.StatusOK, http.StatusOK, http.StatusConflict}, got)
	assert.Equal(t, 2, s.rows(t, "pictures"))
}

// meeting is a storage whose first files wait for each other.
type meeting struct {
	blob.Store
	missing atomic.Int32
	all     chan struct{}
}

func (m *meeting) Put(ctx context.Context, name string, content []byte) error {
	if err := m.Store.Put(ctx, name, content); err != nil {
		return err
	}
	if strings.Contains(name, "large") {
		if m.missing.Add(-1) == 0 {
			close(m.all)
		}
		select {
		case <-m.all:
		case <-time.After(10 * time.Second):
			return blobtest.ErrBroken
		}
	}
	return nil
}

func TestUploadsAreLimitedPerMember(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.Pictures.UploadRatePerMinute, cfg.Pictures.UploadBurst = 6, 3
	s := newAppStack(t, cfg)
	ada := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	bea := placesAPI{s, s.createHousehold(t, "bea@example.com", "en")}
	home := ada.home(t)
	photo := picturetest.JPEG(t, 16, 16)
	ada.setPlace(t, home, photo)
	requireRefusal(t, ada.send(t, placePicture(home), []byte("no picture")), http.StatusUnprocessableEntity, "unsupported_picture")
	ada.setPlace(t, home, photo)
	rec := ada.send(t, placePicture(home), photo)
	requireRefusal(t, rec, http.StatusTooManyRequests, "too_many_requests")
	assert.Equal(t, "10", rec.Header().Get("Retry-After"))
	bea.setPlace(t, bea.home(t), photo)
	ada.create(t, "Garage") // the other changes have their own limit
	require.Equal(t, http.StatusNoContent, ada.do(t, http.MethodDelete, placePicture(home), "").Code)
	s.clock.Advance(10 * time.Second)
	ada.setPlace(t, home, photo)
}

// between runs a function between the storage of a file and what follows.
type between struct {
	blob.Store
	then func()
}

func (b *between) Put(ctx context.Context, name string, content []byte) error {
	err := b.Store.Put(ctx, name, content)
	if then := b.then; then != nil {
		b.then = nil
		then()
	}
	return err
}

func TestFilesAreErasedWhateverFails(t *testing.T) {
	t.Parallel()
	for _, kind := range blobtest.Kinds() {
		t.Run(kind.Name, func(t *testing.T) {
			t.Parallel()
			files := kind.Open(t)
			hook := &between{Store: files}
			faulty := &blobtest.Faulty{Store: hook}
			s := newAppStack(t, appConfig(testHTTPConfig()), picturesIn(faulty))
			api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
			home := api.home(t)
			item := api.addItem(t, home, "Drill", "")
			photo := picturetest.JPEG(t, 16, 16)
			first := api.setItem(t, item.Id, photo)
			require.Len(t, files.Names(t), 2)

			// The storage fails while a new picture is added: the old one stays.
			faulty.FailPut.Store(true)
			e := requireRefusal(t, api.send(t, itemPicture(item.Id), photo), http.StatusServiceUnavailable, "unavailable")
			assert.Equal(t, i18n.Render(i18n.English, i18n.ErrorPicturesBusy, nil), e.Message)
			assert.NotEmpty(t, s.logs.Find("the picture storage failed"))
			faulty.FailPut.Store(false)
			assert.Equal(t, http.StatusOK, api.read(t, first.Id, "large").Code)
			require.Len(t, files.Names(t), 3, "the file whose answer was lost is there")
			s.erase(t)
			require.Len(t, files.Names(t), 3, "the storage may still be writing the other")
			s.clock.Advance(10 * time.Minute)
			s.erase(t)
			require.Len(t, files.Names(t), 2)

			// The place goes away between the files and the database's row.
			garage := api.create(t, "Garage")
			hook.then = func() {
				require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, "/api/v1/places/"+garage.Id.String(), "").Code)
			}
			requireRefusal(t, api.send(t, placePicture(garage.Id), photo), http.StatusNotFound, "place_not_found")
			require.Len(t, files.Names(t), 4)
			s.clock.Advance(10 * time.Minute)
			s.erase(t)
			require.Len(t, files.Names(t), 2)

			// The storage does not erase: it is asked again, later each time.
			faulty.FailDelete.Store(true)
			require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, itemPath(item.Id), "").Code)
			requireRefusal(t, api.read(t, first.Id, "large"), http.StatusNotFound, "picture_not_found")
			s.erase(t)
			assert.Len(t, s.logs.Find("picture files not erased: will try again"), 1)
			require.Len(t, files.Names(t), 2)
			faulty.FailDelete.Store(false)
			s.erase(t)
			require.Len(t, files.Names(t), 2, "not at once")
			s.clock.Advance(time.Minute)
			s.erase(t)
			assert.Empty(t, files.Names(t))
			assert.Zero(t, s.rows(t, "picture_erasures"))
			assert.Contains(t, s.scrape(t), `homeganizr_picture_erasures_total{outcome="failed"} 1`)
		})
	}
}

// A storage that does not answer is not asked for every file of a long list,
// which would take its time for each.
func TestErasingStopsWhenTheStorageFails(t *testing.T) {
	t.Parallel()
	files := blobtest.Disk(t)
	faulty := &blobtest.Faulty{Store: files}
	s := newAppStack(t, appConfig(testHTTPConfig()), picturesIn(faulty))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	photo := picturetest.JPEG(t, 16, 16)
	for n := range 8 {
		item := api.addItem(t, home, fmt.Sprintf("Item %d", n), "")
		api.setItem(t, item.Id, photo)
		require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, itemPath(item.Id), "").Code)
	}
	faulty.FailDelete.Store(true)
	s.erase(t)
	assert.Contains(t, s.scrape(t), `homeganizr_picture_erasures_total{outcome="failed"} 5`)
	faulty.FailDelete.Store(false)
	s.clock.Advance(time.Minute)
	s.erase(t)
	assert.Empty(t, files.Names(t))
}

// What a server that died in the middle left behind is erased after an hour.
func TestFilesOfAnUploadThatNeverEndedAreErased(t *testing.T) {
	t.Parallel()
	files := blobtest.Disk(t)
	s := newAppStack(t, appConfig(testHTTPConfig()), picturesIn(files))
	const key = "aaaa0000bbbb1111aaaa0000bbbb1111"
	_, err := s.pool.Exec(t.Context(), `SELECT plan_picture($1, $2)`, key, s.clock.Now().Add(time.Hour))
	require.NoError(t, err)
	require.NoError(t, files.Put(t.Context(), blob.Name(key, blob.Large), []byte("x")))
	s.erase(t)
	require.Len(t, files.Names(t), 1, "it may still be on its way")
	s.clock.Advance(time.Hour)
	s.erase(t)
	assert.Empty(t, files.Names(t))
}

func TestAPictureWhoseFileIsMissingBreaksNothing(t *testing.T) {
	t.Parallel()
	files := &blobtest.Faulty{Store: blobtest.Disk(t)}
	s := newAppStack(t, appConfig(testHTTPConfig()), picturesIn(files))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	pic := api.setPlace(t, home, picturetest.JPEG(t, 16, 16))
	files.FailGet.Store(true)
	e := requireRefusal(t, api.read(t, pic.Id, "small"), http.StatusServiceUnavailable, "unavailable")
	assert.Equal(t, i18n.Render(i18n.English, i18n.ErrorPicturesUnread, nil), e.Message)
	files.FailGet.Store(false)
	for _, name := range files.Written() {
		require.NoError(t, files.Delete(t.Context(), name))
	}
	requireRefusal(t, api.read(t, pic.Id, "small"), http.StatusNotFound, "picture_not_found")
	assert.Len(t, s.logs.Find("a picture has no file in the storage"), 1)
	assert.Equal(t, &pic, api.tree(t)[0].Picture)
	next := api.setPlace(t, home, picturetest.JPEG(t, 16, 16))
	assert.Equal(t, http.StatusOK, api.read(t, next.Id, "small").Code)
}

// Find and the two lists of the whole household show the picture of each row,
// to a member and to an agent, and nothing for a row that has none.
func TestFindAndTheListsShowPictures(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	owner := agentsAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	ada := placesAPI(owner)
	garage := ada.create(t, "Milk garage")
	ada.create(t, "Milk shed")
	const listed = `,"quantity":0,"minimum":1,"expires_on":"2026-12-05"`
	milk := ada.addItem(t, garage.Id, "Milk", listed)
	ada.addItem(t, garage.Id, "Milk powder", listed)
	pictures := map[string]*gen.Picture{"Milk garage": nil, "Milk shed": nil, "Milk": nil, "Milk powder": nil}

	reader := agent(t, s.served(t), owner.create(t, `{"name":"reader","access":"read"}`).Secret)
	both := func(path, tool string, args map[string]any) []string {
		t.Helper()
		rec := ada.do(t, http.MethodGet, path, "")
		require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
		isError, text := useTool(t, reader, tool, args)
		require.False(t, isError, text)
		assert.JSONEq(t, rec.Body.String(), text, "an agent sees the same")
		return []string{rec.Body.String(), text}
	}
	check := func() {
		t.Helper()
		for _, body := range both("/api/v1/search?q=milk", "search_things", map[string]any{"q": "milk"}) {
			var found gen.SearchResults
			require.NoError(t, json.Unmarshal([]byte(body), &found))
			require.Len(t, found.Results, 4)
			for _, r := range found.Results {
				assert.Equal(t, pictures[r.Name], r.Picture, "found: %s", r.Name)
			}
		}
		for path, tool := range map[string]string{expiringPath: "list_expiring_items", lowPath: "list_low_items"} {
			for _, body := range both(path, tool, nil) {
				var list gen.LowItems
				require.NoError(t, json.Unmarshal([]byte(body), &list))
				require.Len(t, list.Items, 2)
				for _, item := range list.Items {
					assert.Equal(t, pictures[item.Name], item.Picture, "%s: %s", tool, item.Name)
				}
			}
		}
	}
	check()
	place, item := ada.setPlace(t, garage.Id, picturetest.JPEG(t, 32, 16)), ada.setItem(t, milk.Id, picturetest.JPEG(t, 64, 16))
	pictures["Milk garage"], pictures["Milk"] = &place, &item
	check()
	require.Equal(t, http.StatusNoContent, ada.do(t, http.MethodDelete, placePicture(garage.Id), "").Code)
	require.Equal(t, http.StatusNoContent, ada.do(t, http.MethodDelete, itemPicture(milk.Id), "").Code)
	pictures["Milk garage"], pictures["Milk"] = nil, nil
	check()
	assert.NotContains(t, ada.do(t, http.MethodGet, "/api/v1/search?q=milk", "").Body.String(), "picture", "absent, not null")
}

func TestAgentsAndPictures(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.HTTP.MaxBodyBytes = 1 << 20 // the default: the largest file an agent sends fits
	s := newAppStack(t, cfg)
	owner := agentsAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	ada := placesAPI{s, owner.cookie}
	home := ada.home(t)
	item := ada.addItem(t, home, "Drill", "")
	base := s.served(t)
	session := agent(t, base, owner.create(t, `{"name":"writer","access":"read_write"}`).Secret)
	photo := picturetest.Photo(t, 64, 32, 1)
	encode := base64.StdEncoding.EncodeToString
	args := func(file []byte) map[string]any {
		return map[string]any{"itemId": item.Id, "placeId": home, "body": encode(file)}
	}
	only := func(id string, file []byte) map[string]any {
		all := args(file)
		out := map[string]any{id: all[id]}
		if file != nil {
			out["body"] = all["body"]
		}
		return out
	}

	isError, text := useTool(t, session, "set_item_picture", only("itemId", photo))
	require.False(t, isError, text)
	assert.Contains(t, text, `"width":64`)
	isError, text = useTool(t, session, "set_place_picture", only("placeId", photo))
	require.False(t, isError, text)
	isError, text = useTool(t, session, "list_places", nil)
	require.False(t, isError, text)
	assert.Contains(t, text, `"picture"`)
	pic := decodeAs[gen.Item](t, ada.do(t, http.MethodGet, itemPath(item.Id), ""), http.StatusOK).Picture
	require.NotNil(t, pic)
	assert.NotContains(t, ada.read(t, pic.Id, "large").Body.String(), picturetest.CameraMake)

	const most = 750_000
	largest := append(bytes.Clone(photo), make([]byte, most-len(photo))...)
	isError, text = useTool(t, session, "set_item_picture", only("itemId", largest))
	require.False(t, isError, text)
	assert.Equal(t, "invalid_arguments", toolCode(t, session, "set_item_picture", only("itemId", append(largest, 0))))
	assert.Equal(t, "invalid_arguments", toolCode(t, session, "set_item_picture", only("itemId", nil)))
	assert.Equal(t, "unsupported_picture", toolCode(t, session, "set_item_picture", only("itemId", []byte("<svg/>"))))
	for _, call := range [][2]string{{"remove_item_picture", "itemId"}, {"remove_place_picture", "placeId"}} {
		isError, text = useTool(t, session, call[0], only(call[1], nil))
		require.False(t, isError, text)
	}
	assert.NotContains(t, ada.do(t, http.MethodGet, "/api/v1/places", "").Body.String(), "picture")

	changes := map[string]string{"set_item_picture": "itemId", "set_place_picture": "placeId", "remove_item_picture": "itemId", "remove_place_picture": "placeId"}
	reader := agent(t, base, owner.create(t, `{"name":"reader","access":"read"}`).Secret)
	narrow := agent(t, base, owner.create(t, `{"name":"narrow","access":"read_write","tools":["set_item_picture"]}`).Secret)
	for tool, id := range changes {
		assert.Contains(t, listTools(t, session), tool)
		assert.NotContains(t, listTools(t, reader), tool)
		assert.Equal(t, "tool_not_on_token", toolCode(t, reader, tool, only(id, photo)))
		if tool != "set_item_picture" {
			assert.Equal(t, "tool_not_on_token", toolCode(t, narrow, tool, only(id, photo)))
		}
	}
	isError, text = useTool(t, narrow, "set_item_picture", only("itemId", photo))
	require.False(t, isError, text)
	owner.changeSettings(t, `{"switch_off":["set_item_picture","set_place_picture","remove_item_picture","remove_place_picture"]}`)
	for tool, id := range changes {
		assert.NotContains(t, listTools(t, session), tool)
		assert.Equal(t, "tool_disabled", toolCode(t, session, tool, only(id, photo)))
	}
}

func TestLivePicturesReachTheHousehold(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	cookie := s.createHousehold(t, "ada@example.com", "en")
	ada := placesAPI{s.appStack, cookie}
	home := ada.home(t)
	item := ada.addItem(t, home, "Drill", "")
	otherCookie := s.createHousehold(t, "bea@example.com", "en")
	phone := s.signIn(t, "ada@example.com")
	first, second, other := s.open(t, cookie), s.open(t, phone), s.open(t, otherCookie)
	next := func(want string) {
		t.Helper()
		for _, l := range []*liveClient{first, second} {
			assert.JSONEq(t, `{"type":"`+want+`"}`, string(l.next(t).raw))
		}
	}
	photo := picturetest.JPEG(t, 16, 16)
	ada.setItem(t, item.Id, photo)
	next("items.changed")
	ada.setPlace(t, home, photo)
	next("places.changed")
	// What changes nothing says nothing.
	requireRefusal(t, ada.send(t, itemPicture(item.Id), []byte("x")), http.StatusUnprocessableEntity, "unsupported_picture")
	require.Equal(t, http.StatusNoContent, ada.do(t, http.MethodDelete, placePicture(home), "").Code)
	next("places.changed")
	require.Equal(t, http.StatusNoContent, ada.do(t, http.MethodDelete, placePicture(home), "").Code)
	require.Equal(t, http.StatusNoContent, ada.do(t, http.MethodDelete, itemPicture(item.Id), "").Code)
	next("items.changed")
	placesAPI{s.appStack, otherCookie}.setPlace(t, placesAPI{s.appStack, otherCookie}.home(t), photo)
	assert.Equal(t, "places.changed", other.next(t).typ, "the other household heard only its own")
}

// upload is a request the test writes on the connection itself, so that it
// decides what of the file is sent, and when.
type upload struct{ conn net.Conn }

// startUpload sends the headers of a request that announces a file of size
// bytes, or one of an unknown size when it is negative.
func (s liveStack) startUpload(t *testing.T, target string, cookie *http.Cookie, size int, headers ...string) upload {
	t.Helper()
	conn, err := (&net.Dialer{}).DialContext(t.Context(), "tcp", s.host)
	require.NoError(t, err)
	t.Cleanup(func() { _ = conn.Close() })
	head := "PUT " + target + " HTTP/1.1\r\nHost: " + s.host + "\r\nContent-Type: " + fileType + "\r\n"
	for i := 0; i+1 < len(headers); i += 2 {
		head += headers[i] + ": " + headers[i+1] + "\r\n"
	}
	if cookie != nil {
		head += "Cookie: " + cookieHeader(cookie) + "\r\n"
	}
	if size < 0 {
		head += "Transfer-Encoding: chunked\r\n"
	} else {
		head += fmt.Sprintf("Content-Length: %d\r\n", size)
	}
	u := upload{conn}
	u.write(t, []byte(head+"\r\n"))
	return u
}

func (u upload) write(t *testing.T, part []byte) {
	t.Helper()
	_, err := u.conn.Write(part)
	require.NoError(t, err)
}

func (u upload) result(t *testing.T) (int, string) {
	t.Helper()
	require.NoError(t, u.conn.SetReadDeadline(time.Now().Add(8*time.Second)))
	res, err := http.ReadResponse(bufio.NewReader(u.conn), nil)
	require.NoError(t, err)
	defer func() { _ = res.Body.Close() }()
	body, err := io.ReadAll(res.Body)
	require.NoError(t, err)
	return res.StatusCode, string(body)
}

// The checks that need no file come before it: a request that is refused is
// answered although nothing of its file ever arrived.
func TestAnUploadIsRefusedBeforeItsFileIsRead(t *testing.T) {
	t.Parallel()
	cfg := liveConfig()
	cfg.Pictures.UploadRatePerMinute, cfg.Pictures.UploadBurst = 1, 5
	s := newLiveStack(t, cfg)
	cookie := s.createHousehold(t, "ada@example.com", "en")
	ada := placesAPI{s.appStack, cookie}
	home := ada.home(t)

	status, body := s.startUpload(t, placePicture(home), nil, picture.MaxBytes).result(t)
	assert.Equal(t, http.StatusUnauthorized, status, body)
	status, body = s.startUpload(t, placePicture(uuid.New()), cookie, picture.MaxBytes).result(t)
	assert.Equal(t, http.StatusNotFound, status, body)

	// Three at once for a household; a fourth is told to try again.
	photo := picturetest.JPEG(t, 16, 16)
	var waiting []upload
	for range 3 {
		u := s.startUpload(t, placePicture(home), cookie, len(photo))
		u.write(t, photo[:10])
		waiting = append(waiting, u)
	}
	require.Eventually(t, func() bool { return s.uploads.InUse() == 3 }, 5*time.Second, 5*time.Millisecond)
	status, body = s.startUpload(t, placePicture(home), cookie, picture.MaxBytes).result(t)
	assert.Equal(t, http.StatusServiceUnavailable, status, body)
	status, body = s.startUpload(t, placePicture(home), cookie, picture.MaxBytes).result(t)
	assert.Equal(t, http.StatusTooManyRequests, status, body)
	for _, u := range waiting {
		u.write(t, photo[10:])
		status, body = u.result(t)
		assert.Equal(t, http.StatusOK, status, body)
	}
	assert.Zero(t, s.uploads.InUse())
}

// Several households with files that hardly arrive do not keep another one out,
// neither from one address or network nor from several.
func TestSlowUploadsLeaveRoomForOthers(t *testing.T) {
	t.Parallel()
	for name, address := range map[string]func(upload int) string{
		"one address":       func(int) string { return "203.0.113.1" },
		"one network":       func(n int) string { return fmt.Sprintf("2001:db8:1:%x::1", n) },
		"several addresses": func(n int) string { return fmt.Sprintf("203.0.113.%d", n/3) },
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			cfg := liveConfig()
			cfg.HTTP.TrustedProxies = "127.0.0.1"
			s := newLiveStack(t, cfg)
			photo := picturetest.JPEG(t, 16, 16)
			var slow []upload
			for n := range 3 {
				cookie := s.createHousehold(t, fmt.Sprintf("slow%d@example.com", n), "en")
				home := placesAPI{s.appStack, cookie}.home(t)
				for range 3 {
					if len(slow) == 8 {
						break // the most of one network
					}
					u := s.startUpload(t, placePicture(home), cookie, picture.MaxBytes, "X-Forwarded-For", address(len(slow)))
					u.write(t, photo[:10])
					slow = append(slow, u)
					require.Eventually(t, func() bool { return s.uploads.InUse() == len(slow) }, 5*time.Second, time.Millisecond)
				}
			}
			cookie := s.createHousehold(t, "ada@example.com", "en")
			home := placesAPI{s.appStack, cookie}.home(t)
			for range 3 {
				u := s.startUpload(t, placePicture(home), cookie, len(photo), "X-Forwarded-For", address(12))
				u.write(t, photo)
				status, body := u.result(t)
				require.Equal(t, http.StatusOK, status, body)
			}
			if name == "several addresses" {
				assert.Equal(t, len(slow), s.uploads.InUse(), "nobody had to go")
				return
			}
			// One lost its place, and was told at once.
			require.Equal(t, len(slow)-1, s.uploads.InUse())
			answered := make(chan string, len(slow))
			for _, u := range slow {
				go func() {
					_ = u.conn.SetReadDeadline(time.Now().Add(time.Second))
					line, _ := bufio.NewReader(u.conn).ReadString('\n')
					answered <- line
				}()
			}
			var lines []string
			for range slow {
				if line := <-answered; line != "" {
					lines = append(lines, line)
				}
			}
			assert.Equal(t, []string{"HTTP/1.1 503 Service Unavailable\r\n"}, lines)
		})
	}
}

// A slow phone has far more time than another request, but not for ever.
func TestASlowUploadHasItsOwnTime(t *testing.T) {
	t.Parallel()
	cfg := liveConfig()
	cfg.HTTP.ReadTimeout, cfg.HTTP.WriteTimeout, cfg.HTTP.RequestTimeout = 300*time.Millisecond, 300*time.Millisecond, 300*time.Millisecond
	cfg.HTTP.UploadTimeout = 3 * time.Second
	s := serveLive(t, newAppStack(t, appConfig(testHTTPConfig())), cfg.HTTP)
	cookie := s.createHousehold(t, "ada@example.com", "en")
	home := placesAPI{s.appStack, cookie}.home(t)
	photo := picturetest.JPEG(t, 64, 64)

	slow := s.startUpload(t, placePicture(home), cookie, len(photo))
	for _, part := range [][]byte{photo[:50], photo[50:100], photo[100:150], photo[150:]} {
		time.Sleep(250 * time.Millisecond)
		slow.write(t, part)
	}
	status, body := slow.result(t)
	assert.Equal(t, http.StatusOK, status, body)

	never := s.startUpload(t, placePicture(home), cookie, len(photo))
	never.write(t, photo[:50])
	status, body = never.result(t)
	assert.Equal(t, http.StatusBadRequest, status, body)
	assert.Contains(t, body, "upload_interrupted")
}

// Only the operations that take a file have a larger limit.
func TestOnlyPicturesMayBeLarge(t *testing.T) {
	t.Parallel()
	cfg := liveConfig()
	cfg.HTTP.MaxBodyBytes = 1 << 20
	s := newLiveStack(t, cfg)
	cookie := s.createHousehold(t, "ada@example.com", "en")
	ada := placesAPI{s.appStack, cookie}
	home := ada.home(t)
	requireRefusal(t, ada.do(t, http.MethodPost, itemsPath, itemBody(home, "x", `,"notes":"`+strings.Repeat("x", 1<<20)+`"`)), http.StatusRequestEntityTooLarge, "payload_too_large")
	requireRefusal(t, s.call(t, http.MethodPost, "/mcp", strings.Repeat("x", 1<<20+1)), http.StatusRequestEntityTooLarge, "payload_too_large")

	// A file whose size is not announced is cut off at the limit.
	u := s.startUpload(t, placePicture(home), cookie, -1)
	u.write(t, fmt.Appendf(nil, "%x\r\n%s", picture.MaxBytes+1, make([]byte, picture.MaxBytes+1)))
	status, body := u.result(t)
	assert.Equal(t, http.StatusRequestEntityTooLarge, status, body)
	assert.Contains(t, body, "payload_too_large")
}

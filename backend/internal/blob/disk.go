package blob

import (
	"context"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
)

// The app's user and its group may use the folder and the files; nobody else
// may. The group is what the backup and the restore run with.
const (
	dirMode  = 0o770
	fileMode = 0o660
	// unfinished marks a file that is being written.
	unfinished = ".tmp"
	probe      = ".write-check"
)

// Disk keeps the files in one folder.
type Disk struct {
	root *os.Root
}

// NewDisk opens the folder, which it creates when it is missing. Every path is
// then resolved inside it by the operating system: no name can leave it.
func NewDisk(dir string) (*Disk, error) {
	if err := os.MkdirAll(dir, dirMode); err != nil {
		return nil, fmt.Errorf("create the picture folder: %w: %w", ErrUnusable, err)
	}
	root, err := os.OpenRoot(dir)
	if err != nil {
		return nil, fmt.Errorf("open the picture folder: %w: %w", ErrUnusable, err)
	}
	return &Disk{root: root}, nil
}

// Put writes the file next to its place, makes sure it is on the disk, and
// then gives it its name, so that a file is never half there.
func (d *Disk) Put(ctx context.Context, name string, content []byte) error {
	if err := errors.Join(checkName(name), ctx.Err()); err != nil {
		return err
	}
	if err := d.write(name+unfinished, content); err != nil {
		return fmt.Errorf("write a picture file: %w", err)
	}
	if err := d.root.Rename(name+unfinished, name); err != nil {
		return fmt.Errorf("name a picture file: %w", err)
	}
	return d.sync()
}

func (d *Disk) write(name string, content []byte) error {
	file, err := d.root.OpenFile(name, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, fileMode)
	if err != nil {
		return err
	}
	_, err = file.Write(content)
	if err == nil {
		err = file.Sync()
	}
	return errors.Join(err, file.Close())
}

// sync makes sure that the folder's list of names is on the disk.
func (d *Disk) sync() error {
	dir, err := d.root.Open(".")
	if err != nil {
		return fmt.Errorf("open the picture folder: %w", err)
	}
	if err := errors.Join(dir.Sync(), dir.Close()); err != nil {
		return fmt.Errorf("save the picture folder: %w", err)
	}
	return nil
}

func (d *Disk) Get(ctx context.Context, name string) ([]byte, error) {
	if err := errors.Join(checkName(name), ctx.Err()); err != nil {
		return nil, err
	}
	file, err := d.root.Open(name)
	if errors.Is(err, fs.ErrNotExist) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, fmt.Errorf("open a picture file: %w", err)
	}
	content, err := readFile(file)
	if err = errors.Join(err, file.Close()); err != nil {
		return nil, fmt.Errorf("read a picture file: %w", err)
	}
	return content, nil
}

func readFile(from io.Reader) ([]byte, error) {
	content, err := io.ReadAll(io.LimitReader(from, maxFile+1))
	if err == nil && len(content) > maxFile {
		err = errTooLarge
	}
	return content, err
}

func (d *Disk) Delete(ctx context.Context, name string) error {
	if err := errors.Join(checkName(name), ctx.Err()); err != nil {
		return err
	}
	removed := false
	for _, path := range []string{name, name + unfinished} {
		err := d.root.Remove(path)
		if err != nil && !errors.Is(err, fs.ErrNotExist) {
			return fmt.Errorf("erase a picture file: %w", err)
		}
		removed = removed || err == nil
	}
	if !removed {
		return nil
	}
	return d.sync()
}

// Check writes and removes a file: a folder that belongs to another user, a
// full disk or a read-only mount shows at start-up, not at the first picture.
func (d *Disk) Check(ctx context.Context) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	if err := d.write(probe, []byte("homeganizr")); err != nil {
		return fmt.Errorf("write to the picture folder: %w: %w", ErrUnusable, err)
	}
	// Another server that checks the same folder may have removed it.
	if err := d.root.Remove(probe); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return fmt.Errorf("remove from the picture folder: %w: %w", ErrUnusable, err)
	}
	return nil
}

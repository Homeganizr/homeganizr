package picture

import "context"

// DecodeForTest gives the memory worked out from a file's header, and the
// decoding alone.
func DecodeForTest(ctx context.Context, file []byte) (int64, func() error, error) {
	h, err := readHeader(file)
	if err != nil {
		return 0, nil, err
	}
	return h.memory, func() error {
		_, err := decode(ctx, file, h.format)
		return err
	}, nil
}

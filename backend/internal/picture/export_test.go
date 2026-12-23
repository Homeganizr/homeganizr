package picture

// MemoryForTest is the memory worked out from a file's header.
func MemoryForTest(file []byte) (int64, error) {
	h, err := readHeader(file)
	return h.memory, err
}

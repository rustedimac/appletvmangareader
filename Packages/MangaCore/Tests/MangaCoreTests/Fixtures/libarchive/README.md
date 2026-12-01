Test archives from libarchive's own test suite (libarchive 3.7.7,
`libarchive/test/test_read_format_rar.rar.uu` and
`test_read_format_rar5_compressed.rar.uu`, uudecoded), BSD 2-clause like the
library in `Sources/CArchive` (see its COPYING). They hold small text and
binary test files, no pictures or books.

- `rar4.rar`: RAR 4. Regular files `test.txt` (20 bytes) and
  `testdir/test.txt` (20 bytes), plus a symlink and folders.
- `rar5.rar`: RAR 5, compressed. One file, `test.bin` (1200 bytes).

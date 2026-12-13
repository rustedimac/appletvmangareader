Test archives from libarchive's own test suite (libarchive 3.7.7 and 3.8.1,
`libarchive/test/test_read_format_rar.rar.uu` and
`test_read_format_rar5_compressed.rar.uu`, uudecoded), BSD 2-clause like the
library in `Sources/CArchive` (see its COPYING). They hold small text and
binary test files, no pictures or books.

- `rar4.rar`: RAR 4. Regular files `test.txt` (20 bytes) and
  `testdir/test.txt` (20 bytes), plus a symlink and folders.
- `rar5.rar`: RAR 5, compressed. One file, `test.bin` (1200 bytes).
- `rar-overflow.rar`: from libarchive 3.8.1,
  `test_read_format_rar_overflow.rar.uu`: the reproducer for CVE-2025-5915
  (one 48-byte entry whose filter block is bigger than the window). Reading
  its data must fail cleanly.

CB7 files made for `LibArchiveTests` with the 7-Zip command line tool (used
only to make them; nothing from it ships). Their "pages" are 40×60 PNGs of
one flat colour each (red, green, blue) written by a script, plus a short
`ComicInfo.xml` (`<Series>Test</Series><Genre>Drama</Genre>`): no pictures
from any book.

- `cb7-lzma2.cb7`: solid LZMA2 (7-Zip's default). `001.png`, `002.png`,
  `003.png` (112 bytes each), `ComicInfo.xml` (64 bytes).
- `cb7-lzma.cb7`: the same with LZMA.
- `cb7-password.cb7`: LZMA2, contents encrypted (password `abc`).
- `cb7-password-names.cb7`: the same with the file names encrypted too.
- `cb7-bzip2.cb7`: BZip2, which isn't supported.
- `cb7-large-stored.cb7`: not solid, no compression: `001.png`, a
  1 MB `002.bin` of zero bytes, `ComicInfo.xml`. Tests that a cover read
  over ranged reads skips the megabyte.


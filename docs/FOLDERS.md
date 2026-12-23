# Folders: books from a NAS share or this device

The **Folder** server type reads books straight from plain folders, with no
Kavita, Komga or other server in between. It's for people who keep their
manga and comics on a NAS or a computer share, or on the iPhone/iPad itself.

Code: `Packages/MangaCore/Sources/MangaCore/Folder/`. Tests:
`FolderLibraryTests`, `WebDAVSourceTests` (TESTING_GUIDE SRV-16).

## Where the files come from

`FolderLibraryClient` (a `MangaServer` like every other type) reads through a
`FolderSource`, picked from the server's address (`FolderSources.make`):

| Address | Source | Status |
| --- | --- | --- |
| `http://` / `https://` | `WebDAVSource`: `PROPFIND` (Depth 1) to list, `GET` to read, `Range` for parts of files. Optional login, Basic or Digest (`PasswordAuthTransport`). | Every device: Add Server → Folder, type the WebDAV address |
| `file://` | `LocalFolderSource`: a folder on this device. **Choose a Folder in Files…** keeps a security-scoped bookmark per server (`FolderBookmarks`, UserDefaults, this device only) that `LocalFolderAccess`'s resolver opens; the saved address is just for the name. **Use the App's Own Folder** saves `file:///on-this-device/`, which stands for the app's Documents folder (shown in Files → On My iPhone → ato。Reader, since `UIFileSharingEnabled`), because its real path changes with app updates. | iPhone and iPad |
| `smb://` | `SMBSource`: our own SMB client (2.0.2, 2.1, 3.1.1) (`Folder/SMB/`, see below). `smb://server/share/folder`; a Windows path (`\\server\share`) typed in the address becomes the same. Optional login (`DOMAIN\user` works); no login tries anonymous, then Guest. | Every device, Apple TV included |

Because it's a normal server type, everything else applies unchanged:
profiles, **All Users / Only me**, the per-profile library picks, the
parental PIN, guest sessions and content filters.

## How folders become libraries, series and chapters

`FolderLayout`:

- Each top-level folder is either a **library** (`MangaCategory.id` = its
  path) or a series of its own, judged from its own listing
  (`FolderLibraryClient.isSeriesFolder`):
  - pictures lying in it: a series (they're its pages);
  - no subfolders (extras folders aside): a series when it holds books;
  - otherwise a series when at least half of its subfolders are named like
    volumes or chapters (`FolderLayout.looksLikeChapterOrVolume`: "Vol 1",
    "v01", "Chapter 3", "Ch.12", "c001", "Season 2", "#5", "第3話", "01화",
    "6권 04화", "제5화", a bare number or range, or mdownloader's one-shot
    label "General"), else a library of series.

  Names decide, not what the first subfolder holds: `Manga/Aaa/001.jpg` is
  a series of pictures in a library, `Beta/Chapter 1/001.jpg` a chapter of
  a series, and only the names tell them apart. Name chapter and volume
  folders with their numbers. With more than 20 top-level folders they're
  all taken as series without looking inside (the usual `Manga/<series>`
  share, where probing would cost a request per series).
- Top-level series and loose books form one more library (id `/`), named
  after the server, or **Other** when there are real libraries too.
- A top-level folder the login may not open is left out; the others show.
  It's tried again each time the libraries load, so it appears once the
  login may open it. If none can be opened, the server shows its login
  error. One that stops opening later stays in the list with its error;
  Home, Search and the genre list go on without it. With more than 20 top-level folders nothing is opened up front, so
  such a folder shows as a series that doesn't open.
- A folder in a library is a **series**. Its chapters, in this order, each
  group in natural name order ("Vol 2" before "Vol 10", extensions ignored):
  1. what sits in subfolders (volumes): archives and other books one folder
     down (`Vol 1/Ch 1.cbz` becomes "Vol 1 · Ch 1"), and picture folders two
     down (`Vol 1/Chapter 1/001.jpg` becomes "Vol 1 · Chapter 1");
  2. loose chapters: CBZ, ZIP, CBR, RAR, CB7 and 7Z archives, PDFs and EPUBs
     in the series folder, each subfolder of pictures, and pictures right in
     the series folder (other than its cover) as one chapter. New chapters
     not yet gathered into a volume folder come after the volumes, as Kavita
     orders them;
  3. specials and extras: anything in a `Specials`, `Extras`, `Omake`,
     `Bonus`, `SP`, `번외`, `외전` or `番外` folder.
- TXT files are chapters only in a folder with nothing else to read. Next to
  archives or pictures they're notes that came with them (`credits.txt`,
  mdownloader's `source.txt` and `external_links.txt`), not chapters.
- A picture chapter's `Extra` folder holds more of its pages, read after
  the main ones (mdownloader's layout, which its CBZs keep too).
- A book file lying directly in a library is a series of one.

### Chapter numbers

`FolderChapterName` reads volume and chapter numbers from each chapter's
file or folder name (the series title taken off the front first), with
Kavita's markers and the Korean rules of mdownloader, which writes the
folders of John's library:

| Name | Volume | Chapter | Title shown |
| --- | --- | --- | --- |
| `Alpha v01.cbz` | 1 | | Volume 1 |
| `Beta c010.5.cbz` | | 10.5 | Chapter 10.5 |
| `[Grp] Xi - c002 (v01) [Digital].cbz` | 1 | 2 | Volume 1 · Chapter 2 |
| `Gamma 002.cbz` (a number alone at the end) | | 2 | Chapter 2 |
| `Chapter 12 - The Storm.cbz` | | 12 | Chapter 12 - The Storm |
| `Vol 1/Ch 3.cbz` (volume from the folder) | 1 | 3 | Volume 1 · Chapter 3 |
| `01화`, `제5화`, `第12話`, `第三話` | | 1, 5, 12, 3 | as named |
| `01.1화`, `1-2화`, `1화 중편` (parts) | | 1.1, 1.2, 1.2 | as named |
| `08-09화`, `01,02화` (ranges) | | 8 (to 9), 1 (to 2) | as named |
| `6권 04화` | 6 | 4 | as named |
| `07화 번외편`, `Omake 1`, `SP01` (specials) | | none | as named |
| `02화 (중복 2)` (mdownloader's second copy) | | 2 | as named |

- A title is tidied to "Volume 1 · Chapter 3" only when the name holds
  nothing but Latin markers and numbers; anything with words, and every
  Korean or Japanese name, keeps its own text.
- Four-digit years in brackets, tags without digits and the series
  title's own digits ("Tower 99") never give numbers.
- The chapter number becomes `Chapter.chapterNumber`, which release groups
  match on and trackers fall back to when a title has no number. A special
  has none, so it's never taken for another release of a chapter.
- The same parser reads every server's chapter titles for trackers, On
  Deck and the reader's progress strip (`trailingNumber: false`): there a
  number at the end after other words ("Level 99") isn't a chapter, but a
  title that is only a number ("12") is.
- Order inside each group (volumes, loose chapters, extras): chapters with
  a volume number first (a loose `Vol 1.cbz` reads with the volume
  folders), then by volume and chapter number, a special right after the
  chapter it's numbered with, unnumbered chapters last, then natural name
  order. A subfolder that isn't a volume keeps its chapters together.
- ComicInfo.xml `Number`/`Volume` inside each archive aren't read for this
  (one ranged read per chapter); the names already carry them in
  mdownloader's CBZ library (`01화.cbz`).
- For mdownloader's future CBZ library (`<library>/<profile>/<series>/<chapter>.cbz`),
  add the server at the CBZ library folder itself, so each profile tree is
  a library.
- Hidden files and NAS leftovers (`@eaDir`, `#recycle`, `$RECYCLE.BIN`,
  `__MACOSX`, `Thumbs.db`…) are skipped.

Ids are paths from the root (`d:Manga/Alpha` for a folder, `f:Manga/Alpha/Vol 1.cbz`
for a file), so **renaming or moving a folder loses its progress and
favorites**, as it would on Kavita after a rescan.

Listings are kept for five minutes (`FolderState`), so browsing doesn't
re-list the share on every screen.

## Reading

- Archives, PDFs, EPUBs and text files open the same way OPDS and Calibre
  downloads do (`DownloadedBook`): the file is read whole into
  `LocalArchiveCache` and unpacked or drawn there. Books come down to a
  file in Caches (`FolderSource.download`), never into memory, so there's
  no size limit: WebDAV uses a download task, SMB writes 1 MB reads as they
  arrive (picking up where it stopped if the connection drops), a folder
  on this device is copied. The archive is then mapped from disk to unpack.
  The reader's download card shows the progress.
- A folder of pictures reads page by page; on this device the page URLs
  are the files themselves.
- Files on a share are addressed as `mangafolder://<server id>/file?p=<path>&v=<size-mtime>`.
  `URLSessionTransport` hands these to `FolderRoutes`, where each Folder
  client registers itself, so the image pipeline and the archive cache
  read them like any other URL. A failed read is tried again when the
  connection was lost, as for any server, and the page says why. The
  version part changes when the file
  does, so caches never serve an old copy.
- CBR/RAR (RAR 4 and RAR 5) and CB7 open through libarchive 3.8.1, vendored
  as the `CArchive` target (BSD licence, readers for RAR, ZIP and 7z only;
  the release files compared one by one with the `v3.8.1` git tag, and the
  RAR fixes for CVE-2025-5914 and -5915, and the read-past-end fix for CVE-2025-5918, included). To update: copy
  the same file names from the new release's `libarchive/` folder over
  these, add any new header the readers include, keep `config.h`.
  7z's LZMA and LZMA2 (what nearly every CB7 uses), plus its BCJ and Delta
  filters, come from the `CLZMA` target: liblzma from XZ Utils 5.8.5,
  decoders only (0BSD licence, `Sources/CLZMA/COPYING.0BSD`; release
  tarball checked against Lasse Collin's signature, only `src/liblzma` C
  files taken, none of the build scripts). Copy, Deflate and PPMd 7z work
  too. A "CBR" that is really a ZIP still goes through `ZipArchive`.
  Password-protected archives and 7z compressed with BZip2 show an error
  that says so ("This archive uses a password, which isn't supported.").
- Covers and ComicInfo for RAR and 7z: a file up to 4 MB is read whole.
  A bigger one is read through `ShareReader`, which hands libarchive the
  file but fetches only the blocks it reads (1 MB at a time, 128 KB for a
  RAR's ComicInfo, at most 64 MB): a 7z's header at the end of the
  file and its first page, a RAR's start. The cover stops at the first
  page. ComicInfo.xml usually comes after every page: a RAR's are skipped
  (about 500 pages fit in the limit), and so are a 7z's that isn't solid; a
  solid 7z's or RAR's have to be read, up to the limit.

## Covers

`mangafolder://<server id>/cover?s=<series id>&v=…`: a `cover`, `folder`,
`poster` or `series` picture in the series folder, else the first page of
its first chapter. For a CBZ only the central directory and that one page
are read, with `Range` requests (`RangedZip`), never the whole archive.

PDFs and EPUBs get a cover made on device (`BookCovers`), the first time a
poster asks for it, never blocking the grid (the image pipeline loads it
like any cover):

- **EPUB** (a ZIP, so read with `RangedZip`): the picture the package
  document names as its cover (EPUB 3 `properties="cover-image"`, EPUB 2
  `<meta name="cover">`), else a picture item whose id or file name says
  "cover", else the first picture on the first page (an `<img>` or an SVG
  `<image>` wrapper), else the first picture in the book. SVG isn't used.
  Only the central directory, `container.xml`, the OPF, maybe the first
  page and the picture itself are fetched.
- **PDF**: page 1 drawn with CoreGraphics (`CGPDFDocument`, since tvOS has
  no PDFKit), 1000 px on the long side, as JPEG. The document reads the
  file through `ShareReader` (128 KB blocks, on demand), so a 300 MB scan
  on a NAS costs its cross-reference table and page 1's objects, not the
  whole file. A damaged PDF that makes CoreGraphics scan everything gives
  up at 48 MB; a password-protected one has no cover. Up to three covers
  are made at once, on a dispatch queue, since CoreGraphics reads
  synchronously.

PDF, EPUB, RAR and 7z covers are kept in Caches (`BookCoverStore`,
`FolderBookCovers/`, 64 MB, oldest dropped first), keyed by server, file
and the series' size and date, on top of the image pipeline's own cache,
so a cover is never drawn or unpacked twice unless the book changes. TXT
books keep the placeholder. Kavita, Komga and OPDS covers come from the
server as before; none of this touches them.

## Content filters

Metadata comes from `ComicInfo.xml`: one in the series folder, else the one
inside its first CBZ (read with `RangedZip`). Genres and tags feed the genre
and tag filters; `AgeRating` (ComicInfo's list, the same as Kavita's) feeds
the age limit. A series without ComicInfo is **unrated**, so the profile's
**Hide Unrated** setting decides whether it shows: a child's profile with an
age limit and Hide Unrated on sees only tagged, allowed series.

When reading a series' ComicInfo fails, the ComicInfo or its archive is
damaged (a damaged page doesn't matter, unless the archive is solid), or a big RAR or 7z reaches the 64 MB limit first (a ComicInfo.xml
in the series folder avoids that), the series isn't unrated: while a profile
has genre, tag or age limits, it gets the strictest level the profile uses.
It shows as usual for everyone else, and the other series aren't affected.
A failed read is never kept and is tried again at the next check, or after
an hour when it waited 5 seconds or more without an answer. A damaged file
is read again at the next launch, one that reached the limit when it
changes. After six files in a row don't answer, the library's other unread
files wait for the next check, and count as unread until then.

Everything in a top-level folder the login may not open gets that level too,
so a series saved from it earlier (Favorites, History) follows the same
rule. The whole check fails only when the share stops answering, or a
top-level folder can't be listed for a reason other than access, and with it
the server's lists for that profile.

The first filter check reads every series' ComicInfo (six at a time) and
keeps it in Caches (`FolderMetadataStore`, one JSON file per server), keyed
by the folder's modified date, so later launches only read changed folders.
It saves after every 50 series, so a check that's cut short goes on from
there at the next launch.

## SMB

`Folder/SMB/` is a small SMB client written for the app, because the
usual SMB libraries are LGPL, which doesn't suit an App Store app:

- `SMB2Client` (an actor, one request at a time on one connection): SMB
  2.0.2, 2.1 and 3.1.1, NTLMv2 sign-in inside SPNEGO (`NTLM.swift`),
  HMAC-SHA256 signing on SMB 2 when the server requires it, and only the
  reads a share needs:
  list a folder (`QUERY_DIRECTORY`), read a file or a byte range (`READ`,
  up to 1 MB at a time with SMB 2.1's large reads), its size.
- `SMBSource` keeps the connection and opens a new one once when it drops.
  `NWSMBStream` is the TCP side (Network.framework, 20 s timeouts).
- Operations take turns request by request (one request on the wire at a
  time), so covers and folder listings keep coming while a book
  downloads, instead of waiting for the whole file.
- A connection unused for 30 s is checked with an SMB ECHO (4 s) before
  the next request. After the device sleeps or the network changes, an
  old connection can look open and never answer; this replaces it in a
  few seconds instead of after the 20 s read timeout.
- Messages: a wrong password says so; a login the server quietly treats
  as Guest (Samba's "map to guest = bad user") says "Signed in as Guest"
  in the connection test; Local Network access turned off for the app
  points to the setting (iPhone/iPad: Settings → Privacy & Security →
  Local Network; Apple TV: Settings → General → Privacy & Security).
- `SMBCrypto`: MD4 and RC4 (NTLM's own algorithms, missing from CryptoKit)
  and the HMACs.

### SMB 3.1.1

Offered alongside 2.0.2 and 2.1; the server picks the newest it speaks
(John chose to add it, 2026-12-03). All in our own code on CryptoKit,
plus CommonCrypto for the one AES block CMAC needs (`SMB3Crypto`):

- Negotiate contexts: pre-authentication integrity (SHA-512 with a
  salt), the AES-128-GCM cipher, and signing with AES-GMAC, else
  AES-CMAC (the default when a server names none, e.g. Windows 10).
- Sign-in hashes every negotiate and session-setup message but the last
  answer; the signing and cipher keys come from the NTLM session key and
  that hash (SP 800-108, HMAC-SHA256). After sign-in every request is
  signed, as 3.1.1 requires for the tree connect.
- Encryption (TRANSFORM_HEADER, AES-128-GCM) when the session or the
  share requires it: every request after that goes encrypted and answers
  are checked and decrypted. Guests can't encrypt, so an encrypted share
  without a login asks for one. A server offering only AES-CCM or
  AES-256 says so.
- SMB 3.0 and 3.0.2 aren't offered (CMAC signing with a different key
  derivation, and CCM encryption): every server that has them also has
  3.1.1 or 2.1. A server limited to 3.0 gets an error that says so.

Tested against Samba 4.19: SMB 2.0.2, 2.1 and 3.1.1 with signing
mandatory (HMAC-SHA256, AES-CMAC and AES-GMAC), a share with
`server smb encrypt = required` (listing and a 50 MB read, byte for
byte), guest, wrong passwords, a 50 MB read with listings in between, a
dropped connection and a frozen one. `SMBTests` covers NTLM with the
MS-NLMP worked example, SPNEGO, addresses, listings, AES-CMAC against
RFC 4493, GCM round trips and negotiate contexts; `SMBLiveTests` runs
against any share given in `MR_SMB_URL` (skipped otherwise).

## Progress

Plain folders have nowhere to write progress, so it stays on the device
(`ServerKind.canSyncProgress` is false), like OPDS and Calibre.

## Add Server

Folder is the last Server Type (a segment, or on an iPhone in portrait,
where six segments don't fit, an item in the Type menu). On every device
the form takes an `smb://` or WebDAV address plus an optional login, like
the other types (the address section is headed **Network Share**). On
iPhone and iPad a **Folder** section comes first: **Choose a Folder in
Files…** (the Files picker also reaches iCloud Drive, USB drives and SMB
servers connected in Files under Browse → ⋯ → Connect to Server), **Use the
App's Own Folder**, and, once a folder is chosen, **Use a Network
Address Instead**. With a folder chosen the address, login and Other
Addresses rows are hidden. A folder picked on one device shows "isn't on
this device" on the others (Apple TV included); removing the server drops
its bookmark.

## Not yet

- Finding servers and shares on the network instead of typing the
  address.

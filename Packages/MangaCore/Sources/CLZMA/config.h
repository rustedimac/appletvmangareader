/* Hand-written configuration for MangaCore's decoder-only liblzma
 * (XZ Utils 5.8.5, 0BSD: see COPYING.0BSD). Only what libarchive's 7z and
 * ZIP readers call: raw LZMA1/LZMA2 with the BCJ and Delta filters
 * (7z, CB7), .lzma and .xz streams. No encoders and no threads. */
#ifndef MANGACORE_LZMA_CONFIG_H
#define MANGACORE_LZMA_CONFIG_H

#define HAVE_STDBOOL_H 1
#define HAVE__BOOL 1
#define HAVE_STDINT_H 1
#define HAVE_INTTYPES_H 1
#define HAVE_INTTYPES_H 1
#define HAVE_STRING_H 1
#define HAVE_LIMITS_H 1
#define SIZEOF_SIZE_T 8

#define HAVE_CHECK_CRC32 1
#define HAVE_CHECK_CRC64 1
#define HAVE_CHECK_SHA256 1

#define HAVE_DECODERS 1
#define HAVE_DECODER_LZMA1 1
#define HAVE_DECODER_LZMA2 1
#define HAVE_DECODER_DELTA 1
#define HAVE_DECODER_X86 1
#define HAVE_DECODER_POWERPC 1
#define HAVE_DECODER_IA64 1
#define HAVE_DECODER_ARM 1
#define HAVE_DECODER_ARMTHUMB 1
#define HAVE_DECODER_ARM64 1
#define HAVE_DECODER_SPARC 1
#define HAVE_DECODER_RISCV 1

/* Plain table CRCs: no CLMUL or ARMv8 CRC instructions to detect. */
#define TUKLIB_SYMBOL_PREFIX lzma_

#endif

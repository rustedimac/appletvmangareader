#!/usr/bin/env python3
"""Signs the Look Up manifests in a build folder (docs/LOOKUP.md, "Signed
releases"). Each manifest gets a "signature": Ed25519 over the text the app
checks (LookupDictionaryManifest.signedText). The checksum in it pins the
database, so the signature vouches for the file too.

The private key is the base64 of its 32 raw bytes, in the environment
variable LOOKUP_SIGNING_KEY (a secret of rustedimac/ato-reader-downloads).
Every signature is checked against signing-key.pub (the key the app holds)
before the script succeeds, so a wrong secret fails the build. Needs
OpenSSL 3 (OPENSSL names it if `openssl` isn't one).

    LOOKUP_SIGNING_KEY=... python3 sign_manifests.py out
"""
import base64, glob, json, os, subprocess, sys, tempfile

PRIVATE_DER = bytes.fromhex("302e020100300506032b657004220420")  # PKCS#8 Ed25519 prefix
PUBLIC_DER = bytes.fromhex("302a300506032b6570032100")            # SubjectPublicKeyInfo prefix


def signed_text(m):
    return "\n".join(["atoreader-lookup-v1", m["schema"], m["version"], m["file"],
                      str(m["bytes"]), m["sha256"].lower()]).encode()


def openssl(*args):
    return subprocess.run([os.environ.get("OPENSSL", "openssl"), *args], check=True, capture_output=True).stdout


def main(folder):
    raw = base64.b64decode(os.environ["LOOKUP_SIGNING_KEY"])
    public = base64.b64decode(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "signing-key.pub")).read())
    assert len(raw) == 32 and len(public) == 32, "keys must be 32 raw bytes"
    paths = sorted(p for p in glob.glob(os.path.join(folder, "*.json")) if "sha256" in json.load(open(p)))
    if not paths:
        sys.exit("no manifests in " + folder)
    with tempfile.TemporaryDirectory() as tmp:
        key, pub, msg, sig = (os.path.join(tmp, n) for n in ("key.der", "pub.der", "msg", "sig"))
        os.umask(0o077)
        open(key, "wb").write(PRIVATE_DER + raw)
        open(pub, "wb").write(PUBLIC_DER + public)
        for path in paths:
            manifest = json.load(open(path))
            open(msg, "wb").write(signed_text(manifest))
            openssl("pkeyutl", "-sign", "-rawin", "-keyform", "DER", "-inkey", key, "-in", msg, "-out", sig)
            openssl("pkeyutl", "-verify", "-rawin", "-pubin", "-keyform", "DER", "-inkey", pub, "-in", msg, "-sigfile", sig)
            manifest["signature"] = base64.b64encode(open(sig, "rb").read()).decode()
            with open(path, "w") as f:
                json.dump(manifest, f, indent=2)
                f.write("\n")
            print("signed", os.path.basename(path))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "out")

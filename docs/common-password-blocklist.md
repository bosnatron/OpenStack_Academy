# Local common-password blocklist

Enrollment and password recovery use the same local check before a verification
challenge is consumed. The application compares 96-bit SHA-256 fingerprints of the
case-folded NFC password, any exact repeated common-word unit, and a pair of
listed common components joined together against the bundled list. The original password is preserved for Argon2id; it is not
sent to a service, logged or added to the list. List loading fails closed if
its embedded length or integrity check fails. Existing passwords remain
verifiable until their owners change them.

Each worker that has not yet loaded the list opens its own handle to the
bundled module. It does not rely on the inherited Perl `DATA` handle's file
position. A preloaded parent may instead pass its already validated in-memory
copy to children. A missing or unreadable module file prevents new-password
validation; normal file-based deployment must include it.

The initial list was derived from SecLists' `Passwords/Common-Credentials/100k-most-used-passwords-NCSC.txt`
at commit `6b02d1ce413399616075bc5f47705ca097e29bf6`, blob
`38eb37702244f55fda75cab281eb2145cd7685b6`. The downloaded source has 99,840
lines and SHA-256
`c2e5696882c603b76bb67a47ee970897e5a76fc4c3f5547abe3d0ca340c576e0`.
Two empty or control-containing lines were excluded; Unicode NFC and case
folding yielded 97,745 unique fingerprints. Fingerprint collisions may cause
a conservative rejection of an unlisted value.
The bundled sorted fingerprint bytes have SHA-256
`6ee21dbdbc03f9cf45088823ffaaa4505769ee14f884dbd3cb209286086844fb`.
The source is a snapshot, not a live service or a comprehensive breach corpus.
It will not detect every weak or compromised password. Updates require a reviewed
local source, regenerated fingerprints, provenance and rerun tests; no password
submitted by a user is needed for that process.

For an offline update, run `perl tools/build-common-passwords.pl SOURCE NEW_FILE`
against a reviewed UTF-8 public list and a new output path. Compare the resulting
module, record source provenance and hashes, review it and rerun the tests before
replacing the bundled module. The build tool does not access the network.

Source: https://github.com/danielmiessler/SecLists/tree/6b02d1ce413399616075bc5f47705ca097e29bf6

## Source licence

MIT License

Copyright (c) 2018 Daniel Miessler

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

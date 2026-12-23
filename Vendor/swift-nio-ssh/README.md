# swift-nio-ssh (vendored)

Version 0.3.8 of [Wellz26/swift-nio-ssh](https://github.com/Wellz26/swift-nio-ssh), the SSH library that Citadel
0.12.1 uses, with one change in `Sources/NIOSSH/ByteBuffer+SSH.swift`: `writeCompositeSSHString` grows the buffer
for the length prefix. Without it the app crashes when a server's key exchange message leaves the buffer full.
apple/swift-nio-ssh has the same fix.

Remove this folder and its entry in `project.yml` once Citadel depends on a release that has it.
Licensed under Apache 2.0 (`LICENSE.txt`).

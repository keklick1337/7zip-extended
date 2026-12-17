# Test archives

`rar/` holds small encrypted RAR archives used by `tests/run_tests.sh` to check the
`-fp` password list on RAR archives (RAR 3.x and RAR 5 formats, encrypted data and
encrypted file names, solid and non-solid).

They are the unencoded test files of the **libarchive** test suite
(https://github.com/libarchive/libarchive, directory `libarchive/test`,
files `test_read_format_rar*.rar.uu`), which is distributed under the BSD 2-Clause
license (see https://github.com/libarchive/libarchive/blob/master/LICENSE).
They were created by the libarchive developers with the RAR archiver.

Passwords (from the libarchive test sources):

| file | format | encrypted file names | passwords |
|---|---|---|---|
| `test_read_format_rar4_encrypted.rar` | RAR 3 | no | `b.txt`: `password`, `d.txt`: `password2` (`a.txt`, `c.txt` are not encrypted) |
| `test_read_format_rar4_solid_encrypted.rar` | RAR 3 | no | all files: `password` (solid) |
| `test_read_format_rar4_encrypted_filenames.rar` | RAR 3 | yes | all files: `password` |
| `test_read_format_rar4_solid_encrypted_filenames.rar` | RAR 3 | yes | all files: `password` (solid) |
| `test_read_format_rar5_encrypted.rar` | RAR 5 | no | `b.txt`: `password`, `d.txt`: `password2` |
| `test_read_format_rar5_solid_encrypted.rar` | RAR 5 | no | all files: `password` (solid) |
| `test_read_format_rar5_encrypted_filenames.rar` | RAR 5 | yes | all files: `password` |
| `test_read_format_rar5_solid_encrypted_filenames.rar` | RAR 5 | yes | all files: `password` (solid) |
| `test_read_format_rar_encryption_data.rar` | RAR 3 | no | all files: `12345678` |
| `test_read_format_rar_encryption_header.rar` | RAR 3 | yes | all files: `12345678` |
| `test_read_format_rar_encryption_partially.rar` | RAR 3 | no | `foo.txt`: `12345678`, `bar.txt` is not encrypted |

The content of every file in the `rar4_*`/`rar5_*` archives is `This is from <name>.txt`.

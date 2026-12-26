# Samples from ExifTool

These files are test images from [ExifTool](https://exiftool.org) 13.71, commit `e326221318b6a720bc2009e9594a32975968f3da`. They are exact copies from its `t/images` folder, sorted into one folder for each kind. Most of them are cut down to their headers.

They are not under the license of this repository. ExifTool's README says:

> Copyright 2003-2026, Phil Harvey
>
> This is free software; you can redistribute it and/or modify it under the same terms as Perl itself (either the Perl Artistic License or GPL).

`LICENSE` is the license file from ExifTool. Only the tests use these files. The libraries and the `files` command do not contain them.

To see what ExifTool reads from a sample, run this command in this folder:

```bash
exiftool -G1 -a -s image/Canon.jpg
```

To add a sample, copy it from the same ExifTool version, or update all of them and the version above.

`../expected.sh` writes what ExifTool reads from all samples to `../expected`. The tests compare with that. After you add a sample, run it again.

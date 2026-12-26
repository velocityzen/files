# Samples from raw.pixls.us

These are the EXIF headers of raw files from [raw.pixls.us](https://raw.pixls.us), an archive of files that camera owners give away. The owners released these four files under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/), so anyone can use them for any purpose.

| Sample | File in the archive | SHA-256 of that file |
|--------|---------------------|----------------------|
| `Sony.arw` | [Sony - ILCE-7SM2 - 12bit 12bit compressed (3:2).ARW](https://raw.pixls.us/getfile.php/1080/nice/Sony%20-%20ILCE-7SM2%20-%2012bit%2012bit%20compressed%20%283%3A2%29.ARW) | `46044fb6a9c805f2b4915cd4970316b4d04b0566bcf5287afaad3ef648d7a3db` |
| `Olympus.orf` | [Olympus - E-PM1 - 16bit (4:3).ORF](https://raw.pixls.us/getfile.php/1079/nice/Olympus%20-%20E-PM1%20-%2016bit%20%284%3A3%29.ORF) | `db8a564def35efaadf72cf74de92fa3959b2ab44bee4e0ec7876305830c59765` |
| `OlympusE10.orf` | [Olympus - E-10 - 16bit (4:3).ORF](https://raw.pixls.us/getfile.php/5424/nice/Olympus%20-%20E-10%20-%2016bit%20%284%3A3%29.ORF) | `2bfdade72439017a60a47aad1e5bbcb1aca36f2be7a21e94a4257a678fb6f4da` |
| `Pentax.pef` | [Pentax - K10D - 12bit 12bit compressed (3:2).PEF](https://raw.pixls.us/getfile.php/2239/nice/Pentax%20-%20K10D%20-%2012bit%2012bit%20compressed%20%283%3A2%29.PEF) | `e35ae4154a468be3154f5f462e884ba5941f010d3e8f23d347fbec14809f44d3` |

`../headers.py` made each sample. It keeps the EXIF directories and their values at the places that they have in the full file, and writes zeros for everything else. It leaves out the picture, the name of the photographer and the notes of the camera maker, which hold serial numbers.

To add a sample, run this command in this folder, and then run `../expected.sh`:

```bash
python3 ../headers.py ~/Downloads/photo.arw raw/Sony.arw
```

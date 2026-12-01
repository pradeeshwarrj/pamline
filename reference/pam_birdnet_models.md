# BirdNET models that pamline can download

Lists the models
[`pam_birdnet_download()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_download.md)
can fetch. BirdNET v2.4 is the stock model of the Python `birdnet`
package, which downloads it itself (from Zenodo record 15050749).
BirdNET+ V3.0 (preview 3.1, global, 11K species) is downloaded from
Zenodo record 20703646 and runs as a custom classifier.

## Usage

``` r
pam_birdnet_models()
```

## Value

A data.frame with columns `model`, `precision`, `size_mb` (approximate
download), `url` (NA when the Python package downloads it), `md5` (NA
when unknown), `classifier_name` (the name to use in the config; `NA`
for the stock model) and `needs_python` (needs the environment of
[`pam_birdnet_setup()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_setup.md)).

## Examples

``` r
pam_birdnet_models()
#>          model   precision size_mb
#> 1 birdnet_v3.0 fp16_pruned    70.5
#> 2 birdnet_v3.0        fp16   270.5
#> 3 birdnet_v3.0        fp32   540.5
#> 4 birdnet_v2.4        int8    46.0
#> 5 birdnet_v2.4        fp16    53.0
#> 6 birdnet_v2.4        fp32    77.0
#>                                                                                                           url
#> 1 https://zenodo.org/records/20703646/files/BirdNET+_V3.0-preview3.1_Global_11K_FP16_pruned.tflite?download=1
#> 2        https://zenodo.org/records/20703646/files/BirdNET+_V3.0-preview3.1_Global_11K_FP16.tflite?download=1
#> 3        https://zenodo.org/records/20703646/files/BirdNET+_V3.0-preview3.1_Global_11K_FP32.tflite?download=1
#> 4                                                                                                        <NA>
#> 5                                                                                                        <NA>
#> 6                                                                                                        <NA>
#>                                md5
#> 1 8bf01e90e2ddf043fc3c161bb0fbbb9e
#> 2 f44dcd9b86294f0a0300098f348cf1b2
#> 3 d7fe09a7d7ffd786e470e655c55b95f6
#> 4                             <NA>
#> 5                             <NA>
#> 6                             <NA>
#>                                   classifier_name needs_python
#> 1 BirdNET+_V3.0-preview3.1_Global_11K_FP16_pruned        FALSE
#> 2        BirdNET+_V3.0-preview3.1_Global_11K_FP16        FALSE
#> 3        BirdNET+_V3.0-preview3.1_Global_11K_FP32        FALSE
#> 4                                            <NA>         TRUE
#> 5                                            <NA>         TRUE
#> 6                                            <NA>         TRUE
```

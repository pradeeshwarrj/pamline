# BirdNET models that pamline can download

Lists the models
[`pam_birdnet_download()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_download.md)
can fetch. BirdNET v2.4 and the official BirdNET 3.0 (11,725 classes:
11,709 animal species and 16 non-animal sound classes; Apache-2.0) are
stock models of the Python `birdnet` package, which downloads them
itself. `birdnet_v3.0_preview` is the old BirdNET+ V3.0 preview 3.1
(global, 11K species), downloaded from Zenodo record 20703646 and run as
a custom classifier. It is deprecated and will be removed in the next
release; its labels differ from the final 3.0.

## Usage

``` r
pam_birdnet_models()
```

## Value

A data.frame with columns `model`, `precision`, `size_mb` (approximate
download), `url` (NA when the Python package downloads it), `md5` (NA
when unknown), `classifier_name` (the name to use in the config; `NA`
for the stock models) and `needs_python` (needs the environment of
[`pam_birdnet_setup()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_setup.md)).

## Examples

``` r
pam_birdnet_models()
#>                  model   precision size_mb
#> 1         birdnet_v3.0        fp32   350.0
#> 2         birdnet_v3.0        fp16   170.0
#> 3 birdnet_v3.0_preview fp16_pruned    70.5
#> 4 birdnet_v3.0_preview        fp16   270.5
#> 5 birdnet_v3.0_preview        fp32   540.5
#> 6         birdnet_v2.4        int8    46.0
#> 7         birdnet_v2.4        fp16    53.0
#> 8         birdnet_v2.4        fp32    77.0
#>                                                                                                           url
#> 1                                                                                                        <NA>
#> 2                                                                                                        <NA>
#> 3 https://zenodo.org/records/20703646/files/BirdNET+_V3.0-preview3.1_Global_11K_FP16_pruned.tflite?download=1
#> 4        https://zenodo.org/records/20703646/files/BirdNET+_V3.0-preview3.1_Global_11K_FP16.tflite?download=1
#> 5        https://zenodo.org/records/20703646/files/BirdNET+_V3.0-preview3.1_Global_11K_FP32.tflite?download=1
#> 6                                                                                                        <NA>
#> 7                                                                                                        <NA>
#> 8                                                                                                        <NA>
#>                                md5
#> 1                             <NA>
#> 2                             <NA>
#> 3 8bf01e90e2ddf043fc3c161bb0fbbb9e
#> 4 f44dcd9b86294f0a0300098f348cf1b2
#> 5 d7fe09a7d7ffd786e470e655c55b95f6
#> 6                             <NA>
#> 7                             <NA>
#> 8                             <NA>
#>                                   classifier_name needs_python
#> 1                                            <NA>         TRUE
#> 2                                            <NA>         TRUE
#> 3 BirdNET+_V3.0-preview3.1_Global_11K_FP16_pruned        FALSE
#> 4        BirdNET+_V3.0-preview3.1_Global_11K_FP16        FALSE
#> 5        BirdNET+_V3.0-preview3.1_Global_11K_FP32        FALSE
#> 6                                            <NA>         TRUE
#> 7                                            <NA>         TRUE
#> 8                                            <NA>         TRUE
```

# Download a BirdNET model

Fetches a BirdNET model into a folder of your choice so Stage 3 can use
it. Two models are offered (see
[`pam_birdnet_models()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_models.md)):

- `"birdnet_v3.0"`: BirdNET+ V3.0 preview 3.1, global, 11K species. The
  model and its labels are downloaded from Zenodo (record 20703646), the
  checksum is verified, and the labels CSV is converted to the
  `<name>_Labels.txt` file Stage 3 expects. Use it as a custom
  classifier: `birdnet$model: custom`, `birdnet$model_dir` and
  `birdnet$classifier_name` (the name this function returns).

- `"birdnet_v2.4"`: the stock BirdNET v2.4 model. The Python `birdnet`
  package downloads it (Zenodo record 15050749) into `<dest>`, so it
  needs the environment of `pam_birdnet_setup("inference")`. Use it with
  `birdnet$model: birdnet_v2.4` and the same `birdnet$model_dir`.

Nothing is written outside `dest`.

## Usage

``` r
pam_birdnet_download(
  model = c("birdnet_v3.0", "birdnet_v2.4"),
  precision = NULL,
  dest = NULL,
  cfg = NULL,
  overwrite = FALSE,
  dry_run = FALSE,
  labels_lang = "en_us"
)
```

## Arguments

- model:

  `"birdnet_v3.0"` or `"birdnet_v2.4"`.

- precision:

  Model precision. v3.0: `"fp16_pruned"` (70 MB, default), `"fp16"` or
  `"fp32"`. v2.4: `"fp32"` (default), `"fp16"` or `"int8"`.

- dest:

  Folder to download into (created if needed). Defaults to
  `cfg$birdnet$model_dir`; there is no other default.

- cfg:

  Optional `pam_config` object, used only for `dest`.

- overwrite:

  If TRUE, replace files that already exist.

- dry_run:

  If TRUE, only show what would be downloaded.

- labels_lang:

  Label language of the v2.4 model (default `"en_us"`).

## Value

Invisibly, a list: `model`, `precision`, `dest`, `files`,
`classifier_name` (v3.0; `NA` for v2.4) and `config` (the `birdnet`
settings to use). In an interactive session you are asked to confirm
before anything is downloaded.

## Details

BirdNET+ V3.0 is a developer preview; its files are hosted by the
BirdNET team on Zenodo and may change. A changed file fails the checksum
and is not installed.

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
if (FALSE) { # \dontrun{
# plan only
pam_birdnet_download("birdnet_v3.0", dest = "D:/my_project/models", dry_run = TRUE)

cfg <- pam_config_read("D:/my_project/config/config.yml")
pam_birdnet_download("birdnet_v3.0", cfg = cfg)
pam_birdnet_download("birdnet_v2.4", cfg = cfg)
} # }
```

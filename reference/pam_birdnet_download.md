# Download a BirdNET model

Fetches a BirdNET model into a folder of your choice so Stage 3 can use
it. Three models are offered (see
[`pam_birdnet_models()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_models.md)):

- `"birdnet_v3.0"`: the official BirdNET 3.0 (11,725 classes,
  Apache-2.0). The Python `birdnet` package downloads it into `<dest>`,
  so it needs the environment of `pam_birdnet_setup("inference")`. Use
  it with `birdnet$model: birdnet_v3.0` and the same
  `birdnet$model_dir`.

- `"birdnet_v2.4"`: the stock BirdNET v2.4 model, downloaded the same
  way (Zenodo record 15050749). Use it with
  `birdnet$model: birdnet_v2.4`.

- `"birdnet_v3.0_preview"` (deprecated): BirdNET+ V3.0 preview 3.1,
  global, 11K species. The model and its labels are downloaded from
  Zenodo (record 20703646), the checksum is verified, and the labels CSV
  is converted to the `<name>_Labels.txt` file Stage 3 expects. Use it
  as a custom classifier: `birdnet$model: custom`, `birdnet$model_dir`
  and `birdnet$classifier_name` (the name this function returns). It
  will be removed in the next release, and its labels differ from the
  final 3.0.

Nothing is written outside `dest`.

## Usage

``` r
pam_birdnet_download(
  model = c("birdnet_v3.0", "birdnet_v2.4", "birdnet_v3.0_preview"),
  precision = NULL,
  dest = NULL,
  cfg = NULL,
  overwrite = FALSE,
  dry_run = FALSE,
  labels_lang = "en_us",
  library = NULL
)
```

## Arguments

- model:

  `"birdnet_v3.0"`, `"birdnet_v2.4"` or `"birdnet_v3.0_preview"`.

- precision:

  Model precision. v3.0: `"fp32"` (about 350 MB, default) or `"fp16"`
  (about 170 MB). v2.4: `"fp32"` (default), `"fp16"` or `"int8"`. v3.0
  preview: `"fp16_pruned"` (70 MB, default), `"fp16"` or `"fp32"`.

- dest:

  Folder to download into (created if needed). Defaults to
  `cfg$birdnet$model_dir`; there is no other default.

- cfg:

  Optional `pam_config` object, used only for `dest`.

- overwrite:

  If TRUE, replace files that already exist (preview only).

- dry_run:

  If TRUE, only show what would be downloaded.

- labels_lang:

  Label language of the stock models (default `"en_us"`; the v3.0 list
  differs from the v2.4 list).

- library:

  Interpreter the model will run on: `"onnx"` (the default for
  `"birdnet_v3.0"`, which then downloads the ONNX file), `"tflite"` or
  `"litert"` (the TFLite file; the default and only choice for 2.4).
  Defaults to `cfg$birdnet$library` when `cfg` sets it.

## Value

Invisibly, a list: `model`, `precision`, `dest`, `files`,
`classifier_name` (preview only; `NA` otherwise) and `config` (the
`birdnet` settings to use). In an interactive session you are asked to
confirm before anything is downloaded.

## Details

Species lists, thresholds and validations made with the 2.4 model or
with the preview do not carry over to the official 3.0: it has other
classes in another order, and its scores are not on the 2.4 scale, so
redo the confidence calibration (Stage 5c) when you change models.
[`pam_species_list()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_list.md)
still uses the BirdNET 2.4 location model. The preview files are hosted
by the BirdNET team on Zenodo and may change; a changed file fails the
checksum and is not installed.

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
if (FALSE) { # \dontrun{
# plan only
pam_birdnet_download("birdnet_v3.0", dest = "D:/my_project/models", dry_run = TRUE)

cfg <- pam_config_read("D:/my_project/config/config.yml")
pam_birdnet_download("birdnet_v3.0", cfg = cfg)
pam_birdnet_download("birdnet_v2.4", cfg = cfg)
} # }
```

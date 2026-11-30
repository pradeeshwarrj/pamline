# Read and validate a pamline configuration file

Read and validate a pamline configuration file

## Usage

``` r
pam_config_read(path)
```

## Arguments

- path:

  Path to a YAML config file (required). There is no default: pamline
  never looks for a configuration in the working directory.

## Value

A named list of class `pam_config`, with all paths resolved against
`paths$project_root`.

## Details

Missing keys fall back to the template defaults
(`system.file("extdata", "config_template.yml", package = "pamline")`).
A relative `paths$project_root` is resolved against the folder that
holds the config file, not the working directory. The template uses
`".."`, so a config saved as `<project>/config/config.yml` points at
`<project>`.

## Examples

``` r
ex <- pam_example_project()
cfg <- pam_config_read(ex$config)
cfg$birdnet$run_id
#> [1] "run01"
cfg$paths$audio_standardized
#> [1] "C:/Users/ADMIN/AppData/Local/Temp/RtmpYvFLEF/pamline_example_585c34561066/data/standardized"
```

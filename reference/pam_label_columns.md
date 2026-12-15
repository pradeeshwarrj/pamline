# Annotation table: columns and constructors

Every annotation workflow in pamline (Raven selection tables, Audacity
label tracks, generic spreadsheets) is converted into one canonical
table with the columns returned by `pam_label_columns()`. One row is one
labeled sound: a time span in seconds (`start_s`, `end_s`) in a
recording (`file`), optionally bounded in frequency (`low_hz`,
`high_hz`), with the species and descriptive fields.

## Usage

``` r
pam_label_columns()
```

## Value

`pam_label_columns()` returns the canonical column names, in order.

## Details

This is a standalone tool for building training data for a custom
BirdNET classifier. It is not a workflow stage and no workflow function
calls it. Use
[`pam_label_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_app.md)
or
[`pam_label_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_read.md)
to get annotations,
[`pam_label_clips()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_clips.md)
to cut them into one folder of clips per label,
[`pam_birdnet_train_prepare()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_prepare.md)
to check that folder, and
[`pam_birdnet_train()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train.md)
or
[`pam_train_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_train_app.md)
to train.

## Examples

``` r
pam_label_columns()
#>  [1] "file"            "start_s"         "end_s"           "low_hz"         
#>  [5] "high_hz"         "common_name"     "scientific_name" "sound_type"     
#>  [9] "sex"             "life_stage"      "confidence"      "notes"          
#> [13] "source"          "annotator"       "created"         "id"             
```

# Folder-safe class name for a species

Builds the name of a class folder from a species' names, safe on
Windows, macOS and Linux. Illegal characters (`< > : " / \ | ? *` and
control characters) are removed, runs of spaces are collapsed, trailing
dots and spaces are dropped, reserved Windows device names (`CON`,
`NUL`, `COM1` and so on) get a trailing underscore and the result is cut
to `max_chars` characters. Underscores inside a name become spaces,
because the underscore joins the scientific and common name.

## Usage

``` r
pam_label_class_name(
  common,
  scientific = NA_character_,
  style = c("scientific_common", "scientific", "common"),
  max_chars = 100
)
```

## Arguments

- common:

  Common name (character vector).

- scientific:

  Scientific name (character vector).

- style:

  `"scientific_common"` (default, `Genus species_Common name`),
  `"scientific"` or `"common"`. If the requested name is missing the
  other one is used.

- max_chars:

  Maximum length of the result. Default 100.

## Value

Character vector, `NA` where both names are missing.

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
pam_label_class_name("Common Chaffinch", "Fringilla coelebs")
#> [1] "Fringilla coelebs_Common Chaffinch"
pam_label_class_name("Great Tit", "Parus major", style = "common")
#> [1] "Great Tit"
pam_label_class_name("a/b: c?", NA)
#> [1] "ab c"
pam_label_class_name("CON", NA)
#> [1] "CON_"
```

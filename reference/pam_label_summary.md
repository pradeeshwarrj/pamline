# Summarize an annotation table

Counts annotations per species and per recording.

## Usage

``` r
pam_label_summary(tbl)
```

## Arguments

- tbl:

  An annotation table, see
  [`pam_label_table()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_table.md).

## Value

A list with two data.tables: `by_species` (`species`, `n`, `n_files`,
`total_s`, the summed annotated time) and `by_file` (`file`, `n`,
`n_species`). The species name is `common_name`, or `scientific_name`
where there is no common name, or `"(unlabeled)"`.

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
tbl <- pam_label_table(data.frame(
  file = c("a.wav", "a.wav", "b.wav"), start_s = c(1, 5, 2),
  end_s = c(2, 6.5, 3), common_name = c("Great Tit", "Blackbird", "Great Tit")
))
pam_label_summary(tbl)
#> $by_species
#>      species     n n_files total_s
#>       <char> <int>   <int>   <num>
#> 1: Great Tit     2       2     2.0
#> 2: Blackbird     1       1     1.5
#> 
#> $by_file
#>      file     n n_species
#>    <char> <int>     <int>
#> 1:  a.wav     2         2
#> 2:  b.wav     1         1
#> 
```

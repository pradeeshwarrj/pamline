# Share a validation sample among reviewers

Splits the drawn clips evenly among the reviewers, species by species,
so that everyone gets a similar mix. A share of the clips (`overlap`)
goes to every reviewer; these show how well the reviewers agree (see
[`pam_reviewer_agreement()`](https://pradeeshwarrj.github.io/pamline/reference/pam_reviewer_agreement.md)).
Reviewers are not told which clips are shared.

## Usage

``` r
pam_validation_assign(
  cfg,
  run_id = cfg$birdnet$run_id,
  reviewers = cfg$validation$reviewers,
  overlap = pam_or(cfg$validation$overlap, 0.1),
  reassign = FALSE
)
```

## Arguments

- cfg:

  A `pam_config` object.

- run_id:

  Detection run.

- reviewers:

  Names of the reviewers. Defaults to `validation$reviewers`.

- overlap:

  Share of the clips that every reviewer gets, from 0 to 1. Defaults to
  `validation$overlap`, else 0.1. More overlap gives a steadier measure
  of agreement and costs more review time.

- reassign:

  Share out again all clips that nobody has reviewed yet, for example
  after a reviewer left or joined.

## Value

Invisibly, a data.table with `sample_id`, `reviewer` and `shared` (TRUE
for the clips every reviewer gets).

## Details

Sharing a review is optional. Without it, one person reviews everything
and nothing changes.

Clips that already have a reviewer keep them, so call it again after a
new round and only the new clips are shared out.
[`pam_validation_draw()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md)
does this by itself when `validation: reviewers` is set.

## Files

`validation_assignments.csv` lists the clips of each reviewer. Every
reviewer has a verdict file of their own,
`validation_results_<reviewer>.csv`, so people can work at the same
time, also on a shared drive. For reviewers on another computer, see
[`pam_reviewer_pack()`](https://pradeeshwarrj.github.io/pamline/reference/pam_reviewer_pack.md).

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 10))
who <- suppressMessages(pam_validation_assign(ex$cfg, reviewers = c("Asha", "Ravi"), overlap = 0.2))
table(who$reviewer, who$shared)
#>       
#>        FALSE TRUE
#>   Asha     4    2
#>   Ravi     4    2
```

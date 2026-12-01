# Read and clean the deployment sheet

Read and clean the deployment sheet

## Usage

``` r
pam_read_deployments(cfg)
```

## Arguments

- cfg:

  A `pam_config` object. Uses `paths$deployment_sheet`, the
  `deployments` settings and `filenames$timezone`.

## Value

A data.table with the configured columns plus `deploy_start`,
`retrieve_end` (POSIXct, local time) and `recovery_time_missing`. `grid`
is kept exactly as written in the sheet (only surrounding spaces are
trimmed), so any naming convention works as long as it matches the grid
captured by `filenames$pattern`.

## Details

Columns are matched by position (`deployments$columns`); everything is
read as text so leading zeros survive. Repairs applied (and nothing
else): "/" and "." date separators become "-", "." in times becomes ":",
seconds are dropped, a blank recovery time becomes
`deployments$default_recovery_time`, and a recovery year before 2000
(e.g. 15-04-0206) is replaced by the deployment year. Rows that still
can't be parsed get NA and are listed by
[`pam_check_deployments()`](https://pradeeshwarrj.github.io/pamline/reference/pam_check_deployments.md).

Legacy mode: when `deployments$grid_prefix` is set (for example `"G"`),
purely numeric grids are padded to four digits and prefixed (`59`
becomes `"G0059"`); grids that are not purely numeric are left as they
are. Leave `grid_prefix` unset (`null`) to use grids as written.

Run
[`pam_check_deployment_sheet()`](https://pradeeshwarrj.github.io/pamline/reference/pam_check_deployment_sheet.md)
first to find misordered or missing headers, grid names that cannot
match the audio file names, and date or time formats that differ from
the config.

## Examples

``` r
ex <- pam_example_project()
dep <- pam_read_deployments(ex$cfg)
as.data.frame(dep)[, c("deployment_id", "grid", "deploy_start", "retrieve_end")]
#>   deployment_id  grid        deploy_start        retrieve_end
#> 1             1 G0059 2026-04-05 18:00:00 2026-04-08 16:00:00
#> 2             2 G0110 2026-04-01 06:00:00 2026-04-10 18:00:00
```

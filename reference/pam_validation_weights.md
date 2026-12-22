# How likely each sampled event was to be drawn

Every sampling strategy draws at random inside a stratum (one species in
one confidence band), but strata are sampled at very different rates: 25
events of a common species may stand for 5,000, and 25 of a rare one for
30. This gives each sampled event the share of its stratum that has been
drawn over all rounds, and the number of pool events it stands for.

## Usage

``` r
pam_validation_weights(samples, pool, bands)
```

## Arguments

- samples:

  Drawn events (`validation_samples.csv`), or the reviewed samples from
  [`pam_validation_import()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_import.md).

- pool:

  Pool of all events from
  [`pam_validation_pool()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_pool.md).

- bands:

  Confidence band edges used when sampling.

## Value

`samples` with these columns added:

- `n_pool`: events of the species and band in the pool now.

- `n_drawn`: events of the species and band in `samples`.

- `inclusion_prob`: `n_drawn / n_pool`, at most 1; with by-day rounds,
  the combined probability above.

- `weight`: `1 / inclusion_prob`, the pool events one sample stands for.

- `design_known`: FALSE when the weight cannot be trusted, because the
  event is no longer in the pool, lies outside `bands`, or its stratum
  has changed size since it was drawn. Draw a new round if there are
  many.

## Details

The rounds are taken together, so stratified, random and rare rounds can
be mixed, and sample files made before pamline 1.4.0 work as they are.

By-day rounds (`strategy = "occasion"`) draw days, not events. An event
can then enter the sample in two ways, with its day (`occasion_prob`) or
on its own, and its probability is
`occasion_prob + (1 - occasion_prob) * r`, where `r` is the share of the
events of its species and band outside the drawn days that other rounds
took.

## References

Horvitz, D. G. and Thompson, D. J. (1952). A generalization of sampling
without replacement from a finite universe. *Journal of the American
Statistical Association* 47, 663-685.
[doi:10.1080/01621459.1952.10483446](https://doi.org/10.1080/01621459.1952.10483446)

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
pool <- suppressMessages(pam_validation_pool(ex$cfg))
new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 8, pool = pool))
w <- pam_validation_weights(new, pool, bands = unlist(ex$cfg$validation$bands))
as.data.frame(w)[, c("species", "band", "n_pool", "n_drawn", "inclusion_prob", "weight")]
#>                                   species      band n_pool n_drawn
#> 1 Psittacula columboides_Malabar Parakeet 0.70-1.00      3       2
#> 2 Psittacula columboides_Malabar Parakeet 0.50-0.70      2       2
#> 3 Psittacula columboides_Malabar Parakeet 0.50-0.70      2       2
#> 4  Ocyceros griseus_Malabar Gray Hornbill 0.70-1.00      2       2
#> 5  Ocyceros griseus_Malabar Gray Hornbill 0.70-1.00      2       2
#> 6 Psittacula columboides_Malabar Parakeet 0.40-0.50      1       1
#> 7 Psittacula columboides_Malabar Parakeet 0.70-1.00      3       2
#> 8  Ocyceros griseus_Malabar Gray Hornbill 0.50-0.70      2       1
#>   inclusion_prob weight
#> 1      0.6666667    1.5
#> 2      1.0000000    1.0
#> 3      1.0000000    1.0
#> 4      1.0000000    1.0
#> 5      1.0000000    1.0
#> 6      1.0000000    1.0
#> 7      0.6666667    1.5
#> 8      0.5000000    2.0
```

# Species expected at a place and time of year

Makes a species list for a study area with BirdNET's location model, the
same model the BirdNET Analyzer uses for its species list: for a
latitude, longitude and week it gives the chance that each species of
the BirdNET v2.4 list occurs there. Species at or above `threshold` are
listed. The list can be used to keep only the species that can occur in
the study area when the detections are cleaned (see
`processing: species_list_file` in the config and
[`pam_process_detections()`](https://pradeeshwarrj.github.io/pamline/reference/pam_process_detections.md)).

## Usage

``` r
pam_species_list(
  cfg = NULL,
  latitude = NULL,
  longitude = NULL,
  months = NULL,
  weeks = NULL,
  threshold = 0.03,
  model_dir = NULL,
  lang = "en_us",
  write = FALSE,
  python_env = NULL
)
```

## Arguments

- cfg:

  A `pam_config` object, or NULL. Without `latitude` and `longitude`,
  the places are the coordinates of all deployments in the deployment
  sheet (see
  [`pam_read_deployments()`](https://pradeeshwarrj.github.io/pamline/reference/pam_read_deployments.md)).
  It also gives the model folder and the Python environment
  (`birdnet: model_dir`, `birdnet: python_env`) and the place for
  `write = TRUE`.

- latitude, longitude:

  Decimal degrees; vectors for several places. They are rounded to 0.01
  degrees and repeated places are used once.

- months:

  Months of the year, 1 to 12 (for example `3:5`), or NULL.

- weeks:

  Weeks of the year, 1 to 48 (four per month), or NULL. Give `months` or
  `weeks`, not both. NULL for both means the whole year.

- threshold:

  The smallest chance, 0 to 1, for a species to be listed. The default
  0.03 is the BirdNET Analyzer's default. A lower value lists more
  species.

- model_dir:

  Folder where the BirdNET package keeps its models. The location model
  (about 46 MB) is downloaded there the first time. Defaults to
  `birdnet: model_dir` of `cfg`, else a folder in pamline's user data
  directory.

- lang:

  Language of the common names. Default `"en_us"`.

- write:

  If TRUE (needs `cfg`), write `species_list.csv` and
  `species_list.json` (the places, weeks, threshold and model version)
  to the metadata folder.

- python_env:

  Folder of the Python environment with BirdNET. Defaults to
  `birdnet: python_env` of `cfg`, else pamline's inference environment
  (see
  [`pam_birdnet_setup()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_setup.md)).

## Value

A data.table with `scientific_name`, `common_name`, `species` (the
BirdNET label), `probability` (the highest chance over all places and
weeks) and `n_points` (in how many places the species reached the
threshold), sorted by decreasing probability. The attributes `points`,
`weeks` and `threshold` record how it was made.

## Details

A location model estimates where species occur; it is not a checklist.
Check the list against what you know of the study area. The model knows
the species of BirdNET v2.4. A custom classifier or BirdNET+ V3.0 can
use other names, so check that your species are on the list. Sounds that
are not species (for example human voice or engine) are never on it.

**Compared with the BirdNET Analyzer.** The location model file that the
BirdNET Python package downloads is the full-precision (32-bit) copy of
the model; the BirdNET Analyzer ships a half-precision (16-bit) copy of
the same model. The chances differ slightly (by 0.0002 on average, and
by up to 0.02 for a single species, in a test at one place), so species
whose chance is within about 0.005 of the `threshold` can be on one list
and not on the other, and species with similar chances can swap places
in the order. In that test (11.10 N, 76.78 E, whole year, threshold
0.03) the Analyzer listed 272 species and `pam_species_list()` listed
the same 272 and 5 more, whose chances were 0.0304 to 0.0316. At other
places or thresholds a borderline species can also be missing from the
`pam_species_list()` list but on the Analyzer's.

Needs the BirdNET Python environment (see
[`pam_birdnet_setup()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_setup.md))
and, the first time, an internet connection.

## References

Kahl, S., Wood, C. M., Eibl, M. and Klinck, H. (2021). BirdNET: A deep
learning solution for avian diversity monitoring. *Ecological
Informatics*, 61, 101236.
[doi:10.1016/j.ecoinf.2021.101236](https://doi.org/10.1016/j.ecoinf.2021.101236)

## Examples

``` r
if (FALSE) { # \dontrun{
# needs the BirdNET Python environment (pam_birdnet_setup("inference"))
# species for one place, in March to May
sp <- pam_species_list(latitude = 10.4, longitude = 77.0, months = 3:5)
head(sp)

# species for all deployments of a project, the whole year
cfg <- pam_config_read("config/config.yml")
sp <- pam_species_list(cfg, write = TRUE)   # writes metadata/species_list.csv
# then set  processing: species_list_file: "metadata/species_list.csv"
} # }
```

# Check the machine and Python environments needed for BirdNET

Inspects the R session, the machine (CPU cores, RAM, GPU) and the two
pamline BirdNET Python environments, and reports what is missing and
what to do about it. Nothing is installed or changed. TensorFlow is
probed in a separate process, so this never loads Python into your R
session.

## Usage

``` r
pam_birdnet_doctor(
  envs = list(inference = pam_birdnet_env_dir("inference"), training =
    pam_birdnet_env_dir("training"), soundscape = pam_birdnet_env_dir("soundscape")),
  quiet = FALSE,
  cfg = NULL
)
```

## Arguments

- envs:

  Named list with the folders of the "inference", "training" and
  "soundscape" environments. Defaults to pamline's private environments.
  A missing soundscape environment is only a warning: it is needed just
  for `soundscape$engine: maad`.

- quiet:

  If TRUE, return the table without printing it.

- cfg:

  Optional `pam_config` object. When given, the doctor also checks that
  the configured BirdNET model is in place and points to
  [`pam_birdnet_download()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_download.md)
  when it is not.

## Value

Invisibly, a data.frame with columns `check`, `status`
(`ok`/`warn`/`fail`/`info`) and `detail`. Class `pam_birdnet_doctor`.

## Details

Assumptions: on native Windows, TensorFlow has no GPU support, so
pamline runs BirdNET on CPU there; a detected NVIDIA GPU is reported as
information only. An inference environment with `birdnet` older than 1.7
is flagged; recreate it with
`pam_birdnet_setup("inference", recreate = TRUE)`. Run
[`pam_birdnet_setup()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_setup.md)
to create missing environments.

## Examples

``` r
if (FALSE) { # \dontrun{
pam_birdnet_doctor()
} # }
```

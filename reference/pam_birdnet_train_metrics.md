# Read training metrics from a `birdnet-train` log

Extracts the per-epoch history and the final summary that the Analyzer
prints, so runs can be compared (for example with the Analyzer GUI)
without reading the log by hand.

## Usage

``` r
pam_birdnet_train_metrics(log_file, metric = c("val_AUPRC", "val_AUROC"))
```

## Arguments

- log_file:

  Path to a training log (`<output>_train.log`).

- metric:

  The validation score the run kept its best epoch by: "val_AUPRC" (the
  Analyzer's default) or "val_AUROC" (its `autotune_metric`).

## Value

A list: `history` (data.frame with `epoch`, `auprc`, `auroc`, `loss`,
`val_auprc`, `val_auroc`, `val_loss`, `learning_rate`), `best` (list
with the validation `auprc`, `auroc` and `loss` of the kept epoch,
`epoch` and `n_epochs`, the number of epochs run; NA when there is no
history), `n_train` (training clips loaded, before the validation
split), `n_val`, `n_labels` (NA if not found) and `evaluated_on` ("test"
when the Analyzer evaluated a test set, otherwise "validation").

## Details

The log format is the one printed by BirdNET-Analyzer 3.0. The epoch the
classifier keeps is the one early stopping names; when it names none,
the epoch with the best score, as early stopping counts it (an
improvement of at least 0.001). With autotune, only the final training
after the search is read. Logs of BirdNET-Analyzer 2.4.0 are still read.
If the trainer prints something else, the fields come back empty or NA
rather than guessed. Terminal progress bars and TensorFlow messages in
the log are ignored.

## Examples

``` r
if (FALSE) { # \dontrun{
m <- pam_birdnet_train_metrics("E:/models/MyModel_train.log")
m$best$auprc
} # }
```

# Coding standards

Rules a reviewer checks by hand, because no script can check them.

## A validator rule change updates SPEC.md

`SPEC.md` describes the checks that `scripts/validate.sh` makes in two places:

- the "Static (GitOps)" row of the table under **Testing strategy**;
- the paragraph **CI without the age key**, under Implementation decisions.

A change that adds, removes, or changes a rule in `scripts/validate.sh`
updates both passages in the same pull request. A pull request that changes a
rule and leaves either passage as it was is not ready to merge.

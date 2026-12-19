# 1. Effectful `print` and `IoError`

Functions that perform `io` must return a `Result`:

```ruchy
{{#include ../../examples/01_print_io.ruchy}}
```

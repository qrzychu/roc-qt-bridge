.pragma library

// The colors of series 1, 2 and 3: they can be told apart, also by colorblind
// people, on light and on dark.
function color(index, dark) {
    return (dark ? ["#338ced", "#e76624", "#00a888"] : ["#257de0", "#f47230", "#00b894"])[index]
}

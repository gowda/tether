// Breaks a sequence of boxes into lines and stretches each line to the full
// width, the way TeX justifies a paragraph (Knuth and Plass, "Breaking
// Paragraphs into Lines"). Boxes keep their order and never shrink below
// their natural width; every line, the last included, ends flush.
//
// Dynamic programming over break points: best[j] is the least total
// demerits of laying out boxes 0..j-1, and a line from box i to box j-1
// costs the demerits of the stretch it needs. A box wider than a line sits
// alone on its line.

// How badly a line must stretch, as TeX rates it: the cube of the stretch
// ratio, plus one per line so that fewer lines win a tie.
function demerits(slack, natural) {
  const badness = 100 * (slack / natural) ** 3
  return (1 + badness) ** 2
}

// widths: natural box widths; lineWidth: the width to fill; gap: the space
// between neighbours. Returns lines as arrays of box widths after stretching,
// in order, each summing (with its gaps) to lineWidth.
export function justify(widths, lineWidth, gap = 0) {
  const n = widths.length
  const best = new Array(n + 1).fill(Infinity)
  const from = new Array(n + 1).fill(0)
  best[0] = 0

  for (let j = 1; j <= n; j++) {
    let natural = 0
    for (let i = j - 1; i >= 0; i--) {
      natural += widths[i]
      const used = natural + gap * (j - 1 - i)
      if (used > lineWidth && i < j - 1) break

      const cost = best[i] + demerits(Math.max(lineWidth - used, 0), natural)
      if (cost < best[j]) {
        best[j] = cost
        from[j] = i
      }
    }
  }

  const breaks = []
  for (let j = n; j > 0; j = from[j]) breaks.unshift([from[j], j])

  return breaks.map(([i, j]) => stretch(widths.slice(i, j), lineWidth - gap * (j - 1 - i)))
}

// Shares the room of a line among its boxes in proportion to their widths.
function stretch(widths, room) {
  const natural = widths.reduce((sum, w) => sum + w, 0)
  return widths.map((w) => (w * room) / natural)
}

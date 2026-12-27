//! Which place in the preview shows which place in the source, for double-click
//! to go there and for the caret mark. The two texts are paired word by word,
//! inside each block of the renderer's block map.

/// A word of the preview (RichEdit character positions) and the same word in
/// the source (UTF-16 offsets).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pair {
    pub shown: (usize, usize),
    pub src: (usize, usize),
}

fn is_wide(c: char) -> bool {
    matches!(c as u32, 0x2E80..=0x9FFF | 0xAC00..=0xD7AF | 0xF900..=0xFAFF | 0x20000..=0x3FFFF)
}

/// The words of `t` from `from` to `to`; each CJK character is a word of its own.
/// A link in the preview holds its field text (HYPERLINK "url"), which is not
/// shown: with `shown`, skip it.
fn words(t: &[u16], from: usize, to: usize, shown: bool) -> Vec<(usize, usize)> {
    let to = to.min(t.len());
    let from = from.min(to);
    let (mut out, mut at, mut start) = (Vec::new(), from, None::<usize>);
    let (mut hidden, mut quotes) = (false, 0);
    for c in char::decode_utf16(t[from..to].iter().copied()) {
        let c = c.unwrap_or(' ');
        let len = c.len_utf16();
        if shown && c == 'H' && starts(&t[at..to], "HYPERLINK \"") {
            (hidden, quotes) = (true, 0);
        }
        let word = !hidden && c.is_alphanumeric() && !is_wide(c);
        if word {
            start.get_or_insert(at);
        } else if let Some(s) = start.take() {
            out.push((s, at));
        }
        if !hidden && is_wide(c) && c.is_alphanumeric() {
            out.push((at, at + len));
        }
        if hidden && c == '"' {
            quotes += 1;
            hidden = quotes < 2;
        }
        at += len;
    }
    if let Some(s) = start {
        out.push((s, at));
    }
    out
}

fn starts(t: &[u16], s: &str) -> bool {
    t.len() >= s.len() && t.iter().zip(s.encode_utf16()).all(|(&a, b)| a == b)
}

/// The offset where each line of `t` starts.
fn line_starts(t: &[u16]) -> Vec<usize> {
    let mut v = vec![0];
    for (i, &c) in t.iter().enumerate() {
        if c == 10 || (c == 13 && t.get(i + 1) != Some(&10)) {
            v.push(i + 1);
        }
    }
    v
}

/// Pair the words. `blocks` is the (source line, character position) of each block.
pub fn pair(shown: &[u16], src: &[u16], blocks: &[(u32, i32)]) -> Vec<Pair> {
    let lines = line_starts(src);
    let line_at = |l: u32| lines.get(l as usize).copied().unwrap_or(src.len());
    let mut cuts = vec![(0usize, 0usize)];
    for &(line, cp) in blocks {
        let next = (cp.max(0) as usize, line_at(line));
        let last = cuts[cuts.len() - 1];
        if next.0 > last.0 && next.1 > last.1 {
            cuts.push(next);
        }
    }
    cuts.push((shown.len(), src.len()));
    let mut out = Vec::new();
    for w in cuts.windows(2) {
        let a = words(shown, w[0].0, w[1].0, true);
        let b = words(src, w[0].1, w[1].1, false);
        let mut j = 0;
        for &(s, e) in &a {
            // A short word is common: look only close by, so it cannot jump ahead.
            let reach = if e - s < 3 { 8 } else { 400 };
            let hit = b[j..].iter().take(reach).position(|&(x, y)| src[x..y] == shown[s..e]);
            if let Some(k) = hit {
                out.push(Pair { shown: (s, e), src: b[j + k] });
                j += k + 1;
            }
        }
    }
    out
}

/// Move `pos` from one side to the other. `to_src`: from the preview to the source.
pub fn map(pairs: &[Pair], pos: usize, to_src: bool) -> Option<usize> {
    let sides = |p: &Pair| if to_src { (p.shown, p.src) } else { (p.src, p.shown) };
    let n = pairs.partition_point(|p| sides(p).0 .0 <= pos);
    if n == 0 {
        return pairs.first().map(|p| sides(p).1 .0);
    }
    let (from, to) = sides(&pairs[n - 1]);
    let into = pos - from.0;
    if pos <= from.1 {
        return Some((to.0 + into).min(to.1));
    }
    // Between two words: as far past the first one, but not into the next.
    let next = pairs.get(n).map_or(usize::MAX, |p| sides(p).1 .0);
    Some((to.1 + (pos - from.1)).min(next))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn w(s: &str) -> Vec<u16> {
        s.encode_utf16().collect()
    }

    #[test]
    fn a_position_goes_to_the_same_word_both_ways() {
        let src = w("# Title\r\n\r\nSome **bold** and a [link](http://a.example/bold) here.\r\n");
        let shown = w("Title\rSome bold and a HYPERLINK \"http://a.example/bold\"link here.\r");
        let pairs = pair(&shown, &src, &[(0, 0), (2, 6)]);
        let at = |t: &[u16], s: &str| (0..t.len()).find(|&i| t[i..].starts_with(&w(s))).unwrap();
        for word in ["Title", "Some", "bold", "and", "link", "here"] {
            assert_eq!(map(&pairs, at(&shown, word) + 2, true), Some(at(&src, word) + 2), "{word}");
            assert_eq!(map(&pairs, at(&src, word) + 2, false), Some(at(&shown, word) + 2), "{word}");
        }
    }

    #[test]
    fn cjk_and_empty_text() {
        let src = w("**独立**生活");
        let pairs = pair(&w("独立生活\r"), &src, &[(0, 0)]);
        assert_eq!(map(&pairs, 3, true), Some(7));
        assert_eq!(map(&[], 3, true), None);
    }
}

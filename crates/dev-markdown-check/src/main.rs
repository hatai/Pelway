use std::io::Read;

use pulldown_cmark::{Event, HeadingLevel, Options, Parser, Tag, TagEnd};

const HEADING_TEXT: &str = "T3 設定で有効化した MCP サーバーの扱い";
const TABLE_HEADER: &str = "| サーバー名 | 由来と扱い |";
const TABLE_DELIMITER: &str = "|---|---|";

#[derive(Debug)]
struct Heading {
    level: HeadingLevel,
    start: usize,
    end: usize,
    top_level: bool,
    text: String,
}

#[derive(Debug)]
struct HeadingInProgress {
    level: HeadingLevel,
    start: usize,
    top_level: bool,
    text: String,
}

#[derive(Debug, Default)]
struct HtmlScan {
    in_comment: bool,
    h2: bool,
    table: bool,
}

fn tag_boundary(bytes: &[u8], index: usize) -> bool {
    matches!(
        bytes.get(index).copied(),
        None | Some(b' ' | b'\t' | b'\r' | b'\n' | b'\x0c' | b'/' | b'>')
    )
}

fn tag_at(bytes: &[u8], index: usize, name: &str) -> bool {
    if bytes.get(index) != Some(&b'<') {
        return false;
    }
    let name_start = index + 1;
    let name_end = name_start + name.len();
    bytes.get(name_start..name_end) == Some(name.as_bytes()) && tag_boundary(bytes, name_end)
}

impl HtmlScan {
    fn scan(&mut self, text: &str) {
        let lower = text.to_ascii_lowercase();
        let bytes = lower.as_bytes();
        let mut index = 0;
        while index < bytes.len() {
            if self.in_comment {
                if bytes[index..].starts_with(b"-->") || bytes[index..].starts_with(b"--!>") {
                    self.in_comment = false;
                    index += if bytes[index..].starts_with(b"-->") {
                        3
                    } else {
                        4
                    };
                } else {
                    index += 1;
                }
                continue;
            }
            if bytes[index..].starts_with(b"<!--") {
                self.in_comment = true;
                index += 4;
                if bytes[index..].starts_with(b">") {
                    self.in_comment = false;
                    index += 1;
                } else if bytes[index..].starts_with(b"->") {
                    self.in_comment = false;
                    index += 2;
                }
                continue;
            }
            if tag_at(bytes, index, "h2") {
                self.h2 = true;
            }
            if tag_at(bytes, index, "table") {
                self.table = true;
            }
            index += 1;
        }
    }
}

fn scan_markdown(input: &str) -> (Vec<Heading>, Vec<(usize, usize)>, HtmlScan) {
    let mut options = Options::empty();
    options.insert(Options::ENABLE_TABLES);

    let mut stack = Vec::new();
    let mut headings = Vec::new();
    let mut tables = Vec::new();
    let mut current_heading: Option<HeadingInProgress> = None;
    let mut html_scan = HtmlScan::default();

    for (event, range) in Parser::new_ext(input, options).into_offset_iter() {
        match event {
            Event::Start(tag) => {
                let end_tag = tag.to_end();
                match tag {
                    Tag::Heading { level, .. } => {
                        current_heading = Some(HeadingInProgress {
                            level,
                            start: range.start,
                            top_level: stack.is_empty(),
                            text: String::new(),
                        });
                    }
                    Tag::Table(_) => tables.push((range.start, range.end)),
                    _ => {}
                }
                stack.push(end_tag);
            }
            Event::End(TagEnd::Heading(_)) => {
                if let Some(done) = current_heading.take() {
                    headings.push(Heading {
                        level: done.level,
                        start: done.start,
                        end: range.end,
                        top_level: done.top_level,
                        text: done.text,
                    });
                }
                stack.pop();
            }
            Event::End(_) => {
                stack.pop();
            }
            Event::Html(text) | Event::InlineHtml(text) => {
                html_scan.scan(text.as_ref());
            }
            Event::Text(text) | Event::Code(text) => {
                if let Some(heading) = &mut current_heading {
                    heading.text.push_str(&text);
                }
            }
            Event::SoftBreak | Event::HardBreak => {
                if let Some(heading) = &mut current_heading {
                    heading.text.push(' ');
                }
            }
            _ => {}
        }
    }

    (headings, tables, html_scan)
}

fn canonical_atx_heading(raw: &str) -> bool {
    let line = raw.strip_suffix('\n').unwrap_or(raw);
    if line.contains('\n') {
        return false;
    }
    let prefix = format!("## {HEADING_TEXT}");
    if line == prefix {
        return true;
    }
    let Some(rest) = line.strip_prefix(&prefix) else {
        return false;
    };
    let mut chars = rest.chars().peekable();
    if !matches!(chars.next(), Some(' ' | '\t')) {
        return false;
    }
    while matches!(chars.peek(), Some(' ' | '\t')) {
        chars.next();
    }
    let hashes = chars.by_ref().take_while(|c| *c == '#').count();
    if hashes == 0 {
        return false;
    }
    chars.all(|c| matches!(c, ' ' | '\t'))
}

fn trim_horizontal_space_end(line: &str) -> &str {
    line.trim_end_matches([' ', '\t'])
}

fn trim_horizontal_space(line: &str) -> &str {
    line.trim_matches([' ', '\t'])
}

fn valid_server_name(text: &str) -> bool {
    !text.is_empty()
        && text
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-'))
}

fn valid_first_cell(cell: &str) -> bool {
    let cell = trim_horizontal_space(cell);
    let inner = if cell.len() >= 4 && cell.starts_with("``") && cell.ends_with("``") {
        &cell[2..cell.len() - 2]
    } else if cell.len() >= 2 && cell.starts_with('`') && cell.ends_with('`') {
        &cell[1..cell.len() - 1]
    } else {
        cell
    };
    valid_server_name(inner)
}

fn valid_body_row(line: &str) -> bool {
    let line = trim_horizontal_space_end(line);
    let Some(rest) = line.strip_prefix('|') else {
        return false;
    };
    let inner = rest.strip_suffix('|').unwrap_or(rest);
    let cells = inner.split('|').collect::<Vec<_>>();
    cells.len() == 2 && !cells[1].is_empty() && valid_first_cell(cells[0])
}

fn canonical_table_rows(source: &str) -> Result<Vec<String>, &'static str> {
    let mut lines = source.lines();
    if lines.next() != Some(TABLE_HEADER) || lines.next() != Some(TABLE_DELIMITER) {
        return Err("table is not in the canonical format");
    }
    let rows = lines
        .map(|line| {
            if valid_body_row(line) {
                Ok(line.to_owned())
            } else {
                Err("table body row is not in the canonical format")
            }
        })
        .collect::<Result<Vec<_>, _>>()?;
    if rows.is_empty() {
        return Err("table has no body rows");
    }
    Ok(rows)
}

fn delimiter_like(line: &str) -> bool {
    let mut text = trim_horizontal_space(line);
    if let Some(rest) = text.strip_prefix(':') {
        text = rest;
    }
    let hyphen_count = text.chars().take_while(|c| *c == '-').count();
    if hyphen_count == 0 {
        return false;
    }
    text = &text[hyphen_count..];
    if let Some(rest) = text.strip_prefix(':') {
        text = rest;
    }
    text.is_empty()
}

fn structural_line_rejected(line: &str) -> bool {
    if line.starts_with('\t') {
        return true;
    }
    if line.trim().is_empty() {
        return false;
    }
    let trimmed_start = line.trim_start_matches([' ', '\t']);
    let trimmed = trim_horizontal_space(line);
    trimmed_start.starts_with("```")
        || trimmed_start.starts_with("~~~")
        || line.contains('|')
        || line.contains("<!--")
        || line.contains("-->")
        || trimmed_start.starts_with('<')
        || delimiter_like(line)
        || (!trimmed.is_empty() && trimmed.chars().all(|c| c == '='))
}

fn table_preceded_by_blank_line(input: &str, section_start: usize, table_start: usize) -> bool {
    let prefix = &input[section_start..table_start];
    if prefix.is_empty() {
        return false;
    }
    let without_final_newline = prefix.strip_suffix('\n').unwrap_or(prefix);
    without_final_newline.is_empty() || without_final_newline.ends_with('\n')
}

fn scan_outside_table(
    input: &str,
    section_start: usize,
    section_end: usize,
    table_start: usize,
    table_end: usize,
) -> bool {
    let mut pos = section_start;
    while pos < section_end {
        let newline = input[pos..section_end].find('\n').map(|rel| pos + rel);
        let content_end = newline.unwrap_or(section_end);
        let line = &input[pos..content_end];
        let in_table = pos >= table_start && content_end <= table_end;
        if !in_table && structural_line_rejected(line) {
            return false;
        }
        pos = newline.map_or(section_end, |index| index + 1);
    }
    true
}

fn extract_section<'a>(input: &'a str, heading_text: &str) -> Result<&'a str, &'static str> {
    if input.contains('\r') {
        return Err("input contains CR line endings");
    }
    let (headings, _, _) = scan_markdown(input);
    let targets = headings
        .iter()
        .filter(|heading| {
            heading.top_level && heading.level == HeadingLevel::H2 && heading.text == heading_text
        })
        .collect::<Vec<_>>();
    let [target] = targets.as_slice() else {
        return Err("section heading is not exactly one live level-2 heading");
    };
    let section_end = headings
        .iter()
        .filter(|heading| {
            heading.top_level && heading.level <= HeadingLevel::H2 && heading.start > target.start
        })
        .map(|heading| heading.start)
        .min()
        .unwrap_or(input.len());
    Ok(&input[target.start..section_end])
}

fn validate(input: &str) -> Result<Vec<String>, &'static str> {
    if input.contains('\r') {
        return Err("input contains CR line endings");
    }

    let (headings, tables, html_scan) = scan_markdown(input);
    if html_scan.h2 || html_scan.table {
        return Err("input contains a live HTML h2 or table");
    }
    let targets = headings
        .iter()
        .filter(|heading| {
            heading.top_level && heading.level == HeadingLevel::H2 && heading.text == HEADING_TEXT
        })
        .collect::<Vec<_>>();
    let [target] = targets.as_slice() else {
        return Err("target heading is not exactly one live level-2 heading");
    };
    if !canonical_atx_heading(&input[target.start..target.end]) {
        return Err("target heading is not in the canonical ATX format");
    }

    let section_start = target.end;
    let section_end = headings
        .iter()
        .filter(|heading| {
            heading.top_level && heading.level <= HeadingLevel::H2 && heading.start > target.start
        })
        .map(|heading| heading.start)
        .min()
        .unwrap_or(input.len());

    let section_tables = tables
        .iter()
        .filter(|(start, _)| *start >= section_start && *start < section_end)
        .copied()
        .collect::<Vec<_>>();
    if section_tables.len() != 1 {
        return Err("target section does not contain exactly one live table");
    }
    let (table_start, table_end) = section_tables[0];
    if !table_preceded_by_blank_line(input, section_start, table_start) {
        return Err("table is not preceded by a blank line");
    }
    let rows = canonical_table_rows(&input[table_start..table_end])?;
    if !scan_outside_table(input, section_start, section_end, table_start, table_end) {
        return Err("target section contains a non-canonical structural line");
    }
    Ok(rows)
}

fn main() {
    let mut input = String::new();
    if std::io::stdin().read_to_string(&mut input).is_err() {
        std::process::exit(1);
    }
    let args = std::env::args().collect::<Vec<_>>();
    let result = match args.as_slice() {
        [_] => validate(&input).map(|rows| rows.join("\n") + "\n"),
        [_, mode, heading] if mode == "section" => {
            let heading_text = heading.strip_prefix("## ").unwrap_or(heading);
            extract_section(&input, heading_text).map(str::to_owned)
        }
        _ => {
            eprintln!("usage: pelway-dev-markdown-check [section <level-2-heading>]");
            std::process::exit(2);
        }
    };
    match result {
        Ok(output) => print!("{output}"),
        Err(message) => {
            eprintln!("markdown-check: {message}");
            std::process::exit(1);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{
        HEADING_TEXT, HtmlScan, canonical_atx_heading, table_preceded_by_blank_line, valid_body_row,
    };

    #[test]
    fn canonical_heading_accepts_closing_hashes() {
        assert!(canonical_atx_heading(&format!("## {HEADING_TEXT} ##\n")));
        assert!(canonical_atx_heading(&format!("## {HEADING_TEXT}\n")));
        assert!(!canonical_atx_heading(&format!("##  {HEADING_TEXT}\n")));
    }

    #[test]
    fn table_requires_a_blank_line_before_it() {
        let input = "## heading\n\n| a | b |\n|---|---|\n";
        let table_start = input.find('|').unwrap();
        assert!(table_preceded_by_blank_line(
            input,
            "## heading\n".len(),
            table_start
        ));
        assert!(!table_preceded_by_blank_line(
            input,
            "## heading\n".len(),
            "## heading\n".len()
        ));
    }

    #[test]
    fn html_scan_ignores_comments_but_finds_live_tags() {
        let mut scan = HtmlScan::default();
        scan.scan("<!-- <h2>comment</h2><table></table> -->");
        assert!(!scan.h2 && !scan.table);
        scan.scan("<H2\x0c>live</H2><TABLE>");
        assert!(scan.h2 && scan.table);
    }

    #[test]
    fn html_scan_follows_incorrect_or_abrupt_comment_closes() {
        for input in ["<!--><h2>", "<!---><h2>", "<!-- hidden --!><h2>"] {
            let mut scan = HtmlScan::default();
            scan.scan(input);
            assert!(scan.h2, "{input}");
        }
    }

    #[test]
    fn body_rows_follow_the_canonical_shape() {
        assert!(valid_body_row("| claude-code-remote | fixture |"));
        assert!(valid_body_row("| claude-code-remote | fixture"));
        assert!(valid_body_row("| ``claude-code-remote`` | fixture |"));
        assert!(!valid_body_row("claude-code-remote | fixture |"));
        assert!(!valid_body_row("| claude-code-remote | fixture | trailing"));
    }
}

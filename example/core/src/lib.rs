uniffi::setup_scaffolding!();

#[derive(Debug, PartialEq, uniffi::Record)]
pub struct TextStats {
    pub words: u32,
    pub characters: u32,
    pub longest_word: Option<String>,
}

#[derive(uniffi::Object)]
pub struct Analyzer {
    min_word_length: u32,
}

#[uniffi::export]
impl Analyzer {
    #[uniffi::constructor]
    pub fn new(min_word_length: u32) -> Self {
        Self { min_word_length }
    }

    pub fn analyze(&self, text: String) -> TextStats {
        let words = self.words(&text);
        let longest_word = words.iter().max_by_key(|word| word.chars().count()).cloned();
        TextStats {
            words: words.len() as u32,
            characters: text.chars().count() as u32,
            longest_word,
        }
    }

    pub async fn analyze_async(&self, text: String) -> TextStats {
        let stats = self.analyze_later(text).await;
        let has_words = stats.words > 0;
        debug_assert_eq!(has_words, stats.longest_word.is_some());
        stats
    }
}

impl Analyzer {
    async fn analyze_later(&self, text: String) -> TextStats {
        self.analyze(text)
    }

    fn words(&self, text: &str) -> Vec<String> {
        text.split_whitespace()
            .map(|word| word.trim_matches(|c: char| !c.is_alphanumeric()))
            .filter(|word| !word.is_empty() && word.chars().count() >= self.min_word_length as usize)
            .map(str::to_owned)
            .collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn counts_words_and_characters() {
        let analyzer = Analyzer::new(3);
        assert_eq!(
            analyzer.analyze(String::new()),
            TextStats { words: 0, characters: 0, longest_word: None }
        );
        // "un" is below the minimum length, and é counts as one character.
        assert_eq!(
            analyzer.analyze("un café, crème!".into()),
            TextStats { words: 2, characters: 15, longest_word: Some("crème".into()) }
        );
    }
}

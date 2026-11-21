-- Where the editions of the documentation are published. Each edition keeps the
-- page names of its package directories: a page is <edition>/<package>/<page>.html
-- below the domain.
docsDomain = "https://spectralflux.dev/docs/macaulay2/"

-- edition => its directory below docsDomain; the faithful MarkdownDocs edition is
-- at the root, the generated and curated books in directories of their own
editionDirectories = hashTable {
    "MarkdownDocs" => "",
    "Generated" => "book/",
    "Curated" => "curated/"
}

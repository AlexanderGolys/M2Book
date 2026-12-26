-- Render reference pages through the same Markdown documents as the book.
get' = (record, key) -> if record#?key then record#key else null

-- Facts supplied by a corpus take precedence over fresh runtime inspection.
bookFacts = new MutableHashTable
bookFactsFor = key -> (
    name := toString factsSymbol key;
    owner := packageForSymbol factsSymbol key;
    if bookFacts#?(owner, name) then bookFacts#(owner, name)
    else objectFacts key
)

-- A record's field, read as a fact: its value, or null when absent.
recordField = name -> record -> get'(record, name)

-- A field holding a reference key, read as the name it spells, or null.
referenceField = name -> record -> (key := get'(record, name); if key =!= null then refName key)

-- Where a record is defined, file:row, or null when unknown.
definedAt = record -> (
    location := get'(record, "source_location");
    if location =!= null then location#"filename" | ":" | toString location#"start_row"
)

-- The facts a record has among some, each a label and how to read its value,
-- as list items in the order given: the label plain, the value as code, so the
-- value carries the emphasis, "returns `GroebnerBasis`".
factItems = (record, facts) -> select(apply(facts, (label, read) -> (
    value := read record;
    if value =!= null then {label | " ", MdCodeSpan toString value})), item -> item =!= null)

-- A nested fact value: a table as its entries by key, a list as items, else code.
metadataValue = value -> (
    if instance(value, HashTable) then MdList apply(sort keys value, key -> {
        toString key | ": ", metadataValue value#key})
    else if instance(value, BasicList) then MdList apply(toList value, item -> {metadataValue item})
    else MdCodeSpan toString value
)

-- An option as `Key => default`, its facts, and its description from the
-- function's help: "`DegreeLimit => {}`: takes `List`, default of class `List`
-- -- stop after the Gröbner basis in this degree has been computed".
optionItem = option -> (
    allowed := get'(option, "possibleValues") ?? {};
    facts := factItems(option, {("takes", referenceField "valueType"),
        ("default of class", referenceField "defaultType"),
        ("one of", o -> if #allowed > 0 then demark(", ", apply(allowed, toString))),
        ("documented in", recordField "documented_in")});
    description := get'(option, "description") ?? "";
    join({MdCodeSpan(toString option#"key" | " => " | toString option#"default")},
        if #facts > 0 then prepend(": ", flatten between({", "}, facts)) else {},
        if description != "" then prepend(" -- ", recordProse description) else {})
)

-- Prose of a record as inline Markdown: its `$<target>` links and its
-- backticked code as code, "use `$<getChangeMatrix>`" as "use `getChangeMatrix`".
recordProse = text -> (
    pieces := separate("`", replace(///\$<([^>]*)>///, "`$1`", text));
    apply(#pieces, i -> if odd i then MdCodeSpan pieces#i else pieces#i)
)

-- The facts of an object, in the order a reader asks for them.
objectFactFields = {("class", referenceField "class"), ("parent", referenceField "parent"),
    ("returns", referenceField "typical_value"), ("package", recordField "package"),
    ("options accepted", recordField "option_passing"), ("dispatches on", recordField "dispatch"),
    ("value", recordField "value_string"), ("size", recordField "size"), ("defined at", definedAt),
    ("protected", recordField "protected"), ("mutable", recordField "mutable")}

-- The objects related to an object, each a label and the field listing them.
-- Ancestors and subtypes are listed by reference keys, shown as their names.
referenceListFields = set {"ancestors", "subtypes"}
relatedFields = {("ancestors", "ancestors"), ("subtypes", "subtypes"),
    ("instances", "instances"), ("constructors", "constructors"),
    ("common operations", "common_operations"), ("option key for", "option_key_for"),
    ("document tags", "extra_keys"), ("tags", "tags"), ("aliases", "aliases")}

-- The facts of a method installation, in the order a reader asks for them.
installationFactFields = {("returns", referenceField "typicalValue"),
    ("return type exact", recordField "exact"),
    ("domain", installation -> demark(", ", refName \ installation#"domain")),
    ("options accepted", recordField "option_passing"), ("defined at", definedAt)}

-- The runtime facts of an object, the end of its page under help's own title
-- for them: its facts, options, related objects, operator and source.
programmerSection = record -> (
    options := get'(record, "options") ?? {};
    operator := get'(record, "operator");
    source := get'(record, "source");
    MdFile join({MdHeading(2, "For the programmer"), MdList factItems(record, objectFactFields)},
        if #options == 0 then {} else {MdHeading(3, "Options"), MdList apply(options, optionItem)},
        flatten apply(relatedFields, (label, name) -> (
            related := get'(record, name) ?? {};
            if referenceListFields#?name then related = refName \ related;
            if #related == 0 then {} else {MdPara join({label | ": "},
                between(", ", apply(related, name -> MdCodeSpan name)))})),
        if operator === null then {} else {MdHeading(3, "Operator"), metadataValue operator},
        if source === null then {} else {MdHeading(3, "Source"), MdCodeBlock("m2", source)})
)

-- A method's chapter (its heading, then its documentation) with the facts of
-- its installation: its facts under the heading, its options and source, under
-- headings one level deeper than the chapter's, at its end.
withInstallationFacts = (chapter, installation) -> (
    level := (first chapter)#0 + 1;
    options := get'(installation, "options") ?? {};
    source := get'(installation, "source");
    MdFile join({first chapter, MdList factItems(installation, installationFactFields)},
        drop(toList chapter, 1),
        if #options == 0 then {} else {MdHeading(level, "Options"), metadataValue options},
        if source === null then {} else {MdHeading(level, "Source"), MdCodeBlock("m2", source)})
)

-- The chapters of a page, method name => chapter, joined with the facts of the
-- page's object: each chapter with its installation's facts, then a chapter of
-- facts alone for each installation no chapter shows, at a chapter's level.
factChapters = (named, facts, level) -> (
    installations := get'(facts, "methods") ?? {};
    byName := hashTable apply(installations, installation -> installation#"name" => installation);
    shown := set apply(named, first);
    join(apply(named, (name, chapter) -> if byName#?name then
            withInstallationFacts(chapter, byName#name)
        else chapter),
        apply(select(installations, installation -> not shown#?(installation#"name")),
            installation -> withInstallationFacts(MdFile {MdHeading(level,
                MdCodeSpan installation#"name")}, installation)))
)

-- The runtime facts of an object as a Markdown document: its facts, options,
-- related objects and source, then each method installation with its own.
markdown ObjectFacts := MdFile => record -> MdFile prepend(programmerSection record,
    factChapters({}, record, 3))

-- The object a record describes: the package a package record names, else
-- the symbol its package binds to its name, loading that package.
recordKey = record -> (
    owner := refName record#"package";
    pkg := needsPackage owner;
    if record#"kind" === "package" then owner
    else if pkg.Dictionary#?(record#"name") then pkg.Dictionary#(record#"name")
    else factsSymbol record#"name"
)

-- The reference pages of the records of a facts file, written in a directory
-- by package and kind, each the book page showing its object or its curated
-- replacement, with a SUMMARY.md listing them; the number of pages. Pages are
-- written a book at a time: its layout is built once, for the pages records
-- show, and dropped once they are written.
writeReferencePages = (factsPath, outputDir) -> (
    scan(keys bookFacts, key -> remove(bookFacts, key));
    records := apply(select(lines get factsPath, line -> #line > 0), fromJSON);
    scan(records, record -> bookFacts#(refName record#"package", record#"name") = record);
    books := partition(entry -> entry#1#0, select(apply(records, record ->
        (record, bookLocation makeDocumentTag recordKey record)), entry -> entry#1 =!= null));
    summary := flatten apply(sort keys books, book -> (
        layout := packageBookPagesFor(needsPackage book,
            unique apply(books#book, entry -> entry#1#1));
        apply(books#book, (record, location) -> (
            owner := refName record#"package";
            dir := outputDir | "/" | owner | "/" | record#"kind";
            if not isDirectory dir then makeDirectory dir;
            filename := dir | "/" | record#"normalized_name" | ".md";
            override := curatedSources | book | "/" | location#1 | ".md";
            filename << (if fileExists override then get override else
                render(bookPageDocument(book, location#1, layout#(location#1)),
                    ResolveLink => link ->
                        (resolveBookLink siblingBook)(link, {}, "markdown", book))) << close;
            {MdLink {owner | "/" | record#"kind" | "/" | record#"normalized_name" | ".md",
                record#"name"}}))));
    outputDir | "/SUMMARY.md" << render MdFile {
        MdHeading(1, "Macaulay2 Reference"), MdList summary} << close;
    scan(keys bookFacts, key -> remove(bookFacts, key));
    #summary
)

-- Render reference pages through the same Markdown documents as the book.
get' = (record, key) -> if record#?key then record#key else null
refName = key -> last separate("[$]", key)

-- Facts supplied by a corpus take precedence over fresh runtime inspection.
bookFacts = new MutableHashTable
bookFactsFor = key -> (
    name := toString factsSymbol key;
    owner := packageForSymbol factsSymbol key;
    if bookFacts#?(owner, name) then bookFacts#(owner, name)
    else objectFacts key
)

sourceFact = record -> (
    location := get'(record, "source_location");
    if location === null then {} else {{MdBold "Defined at:", " ",
        MdCodeSpan(location#"filename" | ":" | toString location#"start_row")}}
)

metadataValue = value -> (
    if instance(value, HashTable) then MdList apply(sort keys value, key -> {
        MdBold(key | ":"), " ", metadataValue value#key})
    else if instance(value, BasicList) then MdList apply(toList value, item -> {metadataValue item})
    else MdCodeSpan toString value
)

-- Runtime knowledge complements the editable explanations on a book page.
markdown ObjectFacts := MdFile => record -> (
    fields := {
        ("package", "Package"), ("class", "Class"), ("parent", "Parent"),
        ("typical_value", "Result type"), ("protected", "Protected"),
        ("mutable", "Mutable"), ("option_passing", "Options accepted"),
        ("size", "Size"), ("value_string", "Value")};
    items := apply(select(fields, field -> get'(record, field#0) =!= null),
        field -> {MdBold(field#1 | ":"), " ", toString record#(field#0)});
    options := get'(record, "options");
    optionBlocks := if options === null or #options == 0 then {} else {
        MdHeading(3, "Options"), MdList apply(options, option -> {
            MdCodeSpan option#"key", " — default: ", MdCodeSpan toString option#"default",
            if get'(option, "valueType") === null then "" else
                " (type: " | toString option#"valueType" | ")"})};
    related := flatten apply({("ancestors", "Ancestors"), ("subtypes", "Subtypes"),
        ("instances", "Instances"), ("constructors", "Constructors"),
        ("common_operations", "Common operations"), ("option_key_for", "Option key for"),
        ("aliases", "Aliases")},
        (field, title) -> if get'(record, field) === null or #record#field == 0 then {}
        else {MdHeading(3, title), MdList apply(record#field, name -> {MdCodeSpan name})});
    operator := get'(record, "operator");
    operatorBlocks := if operator === null then {} else {
        MdHeading(3, "Operator"), metadataValue operator};
    source := get'(record, "source");
    MdFile join({MdHeading(2, "Runtime facts"), MdList join(items, sourceFact record)}, optionBlocks, related, operatorBlocks,
        if source === null then {} else {
            MdHeading(3, "Source"), MdCodeBlock("m2", source)},
        flatten apply(get'(record, "methods") ?? {}, installation -> {
            MdHeading(3, MdCodeSpan installation#"name"),
            MdList join(sourceFact installation, select({
                {MdBold "Domain:", " ", MdCodeSpan demark(", ", installation#"domain")},
                if get'(installation, "typicalValue") =!= null then
                    {MdBold "Returns:", " ", MdCodeSpan installation#"typicalValue"}
                else null}, item -> item =!= null)),
            if get'(installation, "options") === null or #installation#"options" == 0 then MdFile {}
            else MdFile {MdHeading(4, "Options"), metadataValue installation#"options"},
            if get'(installation, "source") === null then MdFile {} else
                MdFile {MdHeading(4, "Source"), MdCodeBlock("m2", installation#"source")}
        }))
)

writeReferencePages = (factsPath, outputDir) -> (
    scan(keys bookFacts, key -> remove(bookFacts, key));
    records := apply(select(lines get factsPath, line -> #line > 0), fromJSON);
    scan(records, record -> bookFacts#(refName record#"package", record#"name") = record);
    summary := {};
    layouts := new MutableHashTable;
    scan(records, record -> (
        owner := refName record#"package";
        pkg := needsPackage owner;
        key := if record#"kind" === "package" then owner
            else if pkg.Dictionary#?(record#"name") then pkg.Dictionary#(record#"name")
            else factsSymbol record#"name";
        location := bookLocation makeDocumentTag key;
        if location === null then return;
        dir := outputDir | "/" | owner | "/" | record#"kind";
        if not isDirectory dir then makeDirectory dir;
        filename := dir | "/" | record#"normalized_name" | ".md";
        override := curatedSources | location#0 | "/" | location#1 | ".md";
        if not layouts#?(location#0) then (
            requested := select(apply(records, candidate -> (
                candidateKey := if candidate#"kind" === "package" then refName candidate#"package"
                    else factsSymbol candidate#"name";
                bookLocation makeDocumentTag candidateKey
            )), entry -> entry =!= null and entry#0 === location#0);
            layouts#(location#0) = packageBookPagesFor(needsPackage location#0,
                unique apply(requested, entry -> entry#1))
        );
        filename << (if fileExists override then get override else
            render(bookPageDocument(location#0, location#1,
                layouts#(location#0)#(location#1)), ResolveLink => link ->
                (resolveBookLink siblingBook)(link, {}, "markdown", location#0))) << close;
        summary = append(summary, {MdLink {owner | "/" | record#"kind" | "/" |
            record#"normalized_name" | ".md", record#"name"}})
    ));
    outputDir | "/SUMMARY.md" << render MdFile {
        MdHeading(1, "Macaulay2 Reference"), MdList summary} << close;
    scan(keys bookFacts, key -> remove(bookFacts, key));
    #summary
)

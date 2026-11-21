-- A package's documentation as a book in the browser, as viewHelp shows the HTML
-- documentation: written beside the package's HTML documentation, where
-- installPackage would install it, built by mdBook and opened as a file. Served
-- instead, by mdbook serve in the background, a book is rebuilt when it is
-- written again, until M2 exits.

detectCurrentLayout := value Core#"private dictionary"#"detectCurrentLayout"

-- The documentation directory of a package, below the install prefix of
-- installPackage in the layout installPackage chooses for it.
packageDocumentationDirectory := pkgname -> (
    installOptions := options installPackage;
    prefix := toAbsolutePath installOptions.InstallPrefix;
    layoutIndex := detectCurrentLayout prefix ?? (if installOptions.SeparateExec then
                2
            else 1);
    prefix | replace("PKG", pkgname, Layout#layoutIndex#"packagedoc")
)

-- A package's book in an edition, built beside its HTML documentation, and the
-- mdBook source it is built from.
builtBookDirectory := (edition, pkgname) ->
    packageDocumentationDirectory pkgname | toLower edition | "/"
bookSourceDirectory := (edition, pkgname) ->
    packageDocumentationDirectory pkgname | "markdown/" | toLower edition | "/"

-- The book of a package relative to the book of another, in an edition.
installedBook := edition -> (sourcePackage, pkgname) -> relativizeFilename(
    builtBookDirectory(edition, sourcePackage), builtBookDirectory(edition, pkgname)
)

-- The port of the first server; each further book is served on the next port.
firstPort := 3000
-- book source directory => (process id, port) of the server serving it
bookServers := new MutableHashTable

bookToolsInstaller := toAbsolutePath(currentFileDirectory | "install_book_tools.sh")
bookToolNames := {"mdbook", "mdbook-tsitter", "mdbook-katex"}

bookToolsRoot := () -> (
    configured := getenv "M2BOOK_TOOLS_ROOT";
    if configured =!= null and #configured > 0 then
        configured
    else applicationDirectory() | "M2Book/tools"
)

bookCommand := command -> (
    cargoHome := getenv "CARGO_HOME";
    if cargoHome === null or #cargoHome == 0 then
        cargoHome = getenv "HOME" | "/.cargo";
    "PATH=" | shellQuote(getenv "PATH" | ":" | bookToolsRoot() | "/bin:"
            | cargoHome | "/bin")
        | " " | command
)

missingBookTools := () -> select(bookToolNames, tool ->
        run bookCommand("command -v " | shellQuote tool | " >/dev/null 2>&1") != 0)

installBookTools = () -> (
    missing := missingBookTools();
    if #missing > 0 then (
        << "M2Book needs: " << demark(", ", missing) << endl;
        needsCargo := run bookCommand("command -v cargo >/dev/null 2>&1") != 0;
        if needsCargo then
            << "Cargo is missing. Setup will install Rust and Cargo using rustup, then the missing book tools."
            << endl
        else << "Setup will install the missing book tools using Cargo." << endl;
        << "It also checks math rendering and prepares the syntax parsers." << endl;
        << (if needsCargo then
                    "Install Rust/Cargo and the missing book tools now? [y/N] "
                else "Install the missing book tools now? [y/N] ") << flush;
        answer := try read()
            else "";
        if not instance(answer, String) or not match(
            "^[[:space:]]*([Yy]|[Yy][Ee][Ss])[[:space:]]*$", answer
        ) then
            return false;
    );
    status := run bookCommand("M2BOOK_TOOLS_ROOT=" | shellQuote bookToolsRoot()
            | " bash " | shellQuote bookToolsInstaller);
    if status != 0 then
        error "M2Book: book tools setup failed; see the output above";
    missing = missingBookTools();
    if #missing > 0 then
        error("M2Book: book tools are still missing: ", demark(", ", missing));
    true
)

ensureBookTools := () -> (
    if #missingBookTools() > 0 and not installBookTools() then
        error "M2Book: opening the book was cancelled; dependencies were not installed"
)

-- The log of mdBook building or serving a book, beside its source.
bookLog := sourceDir -> replace("/+\\z", "", sourceDir) | ".log"

-- The address of the index of a book built from sourceDir into builtDir.
builtBookAddress := (sourceDir, builtDir) -> (
    log := bookLog sourceDir;
    if run bookCommand concatenate("mdbook build --dest-dir ", shellQuote builtDir, " ",
        shellQuote sourceDir, " > ", shellQuote log, " 2>&1") != 0 then
        error("M2Book: mdbook build failed:\n", get log);
    rootURI | builtDir
)

-- The server of a book built from sourceDir into builtDir, started when there is
-- none; its address.
servedBookAddress := (sourceDir, builtDir) -> (
    if not bookServers#?sourceDir then (
        port := firstPort + #bookServers;
        log := bookLog sourceDir;
        processId := value get("!" | bookCommand concatenate("mdbook serve --hostname 127.0.0.1 --port ",
            toString port, " --dest-dir ", shellQuote builtDir, " ", shellQuote sourceDir, " > ",
            shellQuote log, " 2>&1 & echo $!"));
        -- mdbook serve builds the book before it listens, and exits when it fails
        sleep 1;
        if run("kill -0 " | toString processId) != 0 then
            error("M2Book: mdbook serve failed:\n", get log);
        bookServers#sourceDir = (processId, port));
    concatenate("http://127.0.0.1:", toString last bookServers#sourceDir, "/")
)

addEndFunction(() -> scan(values bookServers, server -> run("kill "
        | toString first server)))

-- (edition, package name, served) => the address of the book written this session
bookAddresses := new MutableHashTable

-- The address of a package's book in an edition: written and built, or served, on
-- first use in a session.
editionAddress := (edition, pkgname, serve) -> (
    if not bookEditions#?edition then
        error("viewBook: expected Edition to be one of ", demark(", ",
            sort keys bookEditions));
    if not instance(serve, Boolean) then
        error "viewBook: expected Serve to be true or false";
    ensureBookTools();
    bookAddresses#(edition, pkgname, serve) ??= (
        sourceDir := bookEditions#edition(needsPackage pkgname,
            bookSourceDirectory(edition, pkgname),
            options generateBookBase, installedBook edition);
        (if serve then
                    servedBookAddress
                else builtBookAddress)(sourceDir,
                    builtBookDirectory(edition, pkgname))
    )
)

-- viewBook is a command, as viewHelp is: without an argument it opens the book
-- of Macaulay2Doc.
viewBookMethod := method(Dispatch => Thing, Options => {
    Edition => "Curated",
    Serve => false
})
viewBookMethod Thing := String => opts -> key -> viewBookMethod(
    if key === () then
        "Macaulay2Doc"
    else makeDocumentTag key, opts
)
viewBookMethod String := String => opts -> key -> viewBookMethod(
    makeDocumentTag key, opts
)
viewBookMethod DocumentTag := String => opts -> tag -> (
    page := bookPageFile tag;
    if page === null then
        error("viewBook: no page of the book shows ", format tag);
    address := editionAddress(opts.Edition, page#0, opts.Serve) | page#1;
    show URL address;
    address
)
viewBook = Command viewBookMethod

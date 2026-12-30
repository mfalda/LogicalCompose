# LogicalCompose

An editor for people who write articles in LaTeX and want to settle the logic
before the prose. You arrange the ideas in a graph and say which one must come
before which; the program keeps the linear text in step, and never lets it break
that order.

![The window: the graph on the left, with the ideas linked to number 11 highlighted by a double click; the texts on the right, with the codes of two arrows](examples/screenshot.png)

This is `examples/example-article.lcp`: its abstract has three parts, and the sign "x=" is
on the ideas whose text uses variables, such as `\program{}`.

The graph and the text are two views of the same document: move a node and the
paragraph moves, drag a paragraph and the node follows. A solid arrow from A to
B means that A comes before B. If a move would break that, it is undone, and the
arrow in the way is shown in red.

## What it does

- Sections, sub-sections, texts, figures, tables, equations and an abstract, in one
  piece or in parts such as Methods and Results
- Title, authors and keywords, written as the class of the journal wants them
- Blueprints to start from: an empirical study (IMRaD) and an informatics article, with
  empty ideas, the arrows between them, and questions to answer in the notes
- Notes on the ideas, for you only: they are never printed
- Solid arrows for precedence, dotted ones for any other relation, with labels
  and, if you want, the reason why each arrow is there
- Arrows from the text too: `@{supported by}{4}` in an idea draws an arrow from idea
  4, "supports", and an arrow drawn in the graph writes its code in the text; LaTeX
  never sees these codes
- References from a `.bib` file, `\ref` and LaTeX commands from lists while
  typing; figures from an image file, tables from the cells of a spreadsheet
- Variables: a number or a name written once and used everywhere, or your own LaTeX
  commands with arguments; a sign on the nodes that use them
- What is linked to an idea, highlighted with a double click
- The paragraphs whose neighbour changed are marked, to be read again
- LaTeX, PDF and Turtle (RDF) output; errors of LaTeX traced to their idea
- A window with the PDF: double-click a place to go to its text, and back
- The whole article in one ZIP, with its `.bib` file and its images
- Optional: questions about an idea to a language model on your own computer

## Quick start

On Windows:

1. Install [SWI-Prolog](https://www.swi-prolog.org), with XPCE, its graphical
   library.
2. For the PDF and the rendered text, install a LaTeX distribution, for example
   [MiKTeX](https://miktex.org); its `latexmk` also needs Perl. You can do this
   later: the graph, the texts and the `.tex` work without it.
3. Download this repository, as a ZIP or with `git clone`.
4. Drop `examples/example-article.lcp` on `LogicalCompose.bat`. It looks for `swipl-win`
   in the PATH, then where SWI-Prolog was installed.

Then, in the window:

1. Click a node: its text box comes into view. Write there, in LaTeX.
2. Drag a node up or down: the order of the article changes.
3. Double-click an empty place in the graph for a new idea.
4. Drag from one node to another with the right button: the first one now comes
   before the second.
5. Double-click a node: its text box goes to the top, and the ideas and arrows
   linked to it stand out. Click an empty area to end.
6. Click a sign "x=", or press F10, for the variables. In a text, `\` suggests them.
7. In a text, type `@` to draw an arrow from another idea: choose the relation, then
   the idea.
8. Press F7 to see the texts as LaTeX renders them, and F5 for the PDF.

The Quick guide (F1) explains the rest. `example-article.lcp` is the article on
LogicalCompose ([arXiv:2612.46978](https://doi.org/10.48550/arXiv.2612.46978)); the figures of its evaluation come from
`evaluation/order.pl`. The abstracts in `example-article.bib` are real ones, from
arXiv: they are there to try *AI > Find supporting evidence* too.

From a command line:

    swipl-win -Depilog=false start.pl examples/example-article.lcp

## Variables

A variable is a name for something that must be the same everywhere: a number, the
name of a program, a notation. To define one, open Edit > Variables... (F10) and
fill in three fields:

| Field | A number | Your own notation |
|---|---|---|
| Name | `patients` | `vect` |
| Arguments | 0 | 1 |
| Stands for | `120` | `\mathbf{#1}` |
| In a text | `We enrolled \patients{} people.` | `$\vect{x}$` |
| In the PDF | We enrolled 120 people. | **x** |

- The name has letters only. The list that opens after `\` suggests it.
- Write `{}` after a name without arguments, or LaTeX drops the blank that
  follows; a warning says so. Inside a formula it is not needed.
- A definition can use other variables, also in a calculation:
  `\inteval{\women+\men}`.
- To change a value, change the definition: the texts stay as they are. A new name
  is also changed in the texts; if you delete a variable, its value takes its place.
- A sign "x=" marks the nodes whose text uses variables. Keep the pointer on it to
  read the values, or click it to open the window.

In LaTeX each variable is a `\newcommand` of the article. `example-article.lcp` has
eleven of them.

### Values computed with R or Python

In the same window, set *Written in* to R or Python and write the code: the value of its
last line becomes the value of the variable. In `example-article.lcp`, `\movesrefused` is
computed with Python and `\cyclic` with R.

- Edit > Recalculate R and Python values (Shift+F10) runs the codes in the order of the
  list, those of one language in one session. R and Python share nothing.
- The values are saved in the `.lcp`: a project opens, and makes its PDF, without R or
  Python. A value whose code has changed is marked, and Create PDF asks what to do.
  Changes in data files are not noticed.
- The code of a project that you did not write is shown to you before it runs, and runs
  only if you allow it.
- If `Rscript` or `python` are not in the PATH, give their path under `[code]` in
  `logicalcompose.ini`.

## Main shortcuts

| Keys | What they do |
| --- | --- |
| Ctrl+T | Title and authors |
| Ctrl+I | New idea |
| Ctrl+Z, Ctrl+Y | Undo, redo |
| Ctrl+Space | Suggestions for a command, a citation or a `\ref` |
| Ctrl+F, F3 | Find and replace, find next |
| F2 | Label and reason of the selected arrow |
| Shift+F2 | Note of the selected idea |
| Ctrl+D | Arrow solid or dotted |
| Ctrl+R | Transition of the selected idea read again |
| Ctrl+G | Ask the AI about the selected idea |
| F10 | Variables |
| Shift+F10 | Recalculate the R and Python values |
| Shift+F9, or double-click it | Highlight what is linked to an idea |
| F9 | Show or hide the arrows of `\ref` |
| F6 | LaTeX source of the whole article |
| F7 | Edit the texts, or see them rendered |
| Shift+F7 | Text box as high as the panel, or as its text |
| F5 | Create the PDF |
| Ctrl+J | Show the selected idea in the PDF |
| F4 | Show or hide the errors and warnings |
| Shift+F4 | Show or hide the list of the arrows, with their reasons |
| Ctrl+L | Auto layout |
| F8 | Fit the graph in its panel |

The menus and the Quick guide show all of them.

## What it needs

- SWI-Prolog with XPCE. Developed with version 11.0.4.
- For the PDF and the rendered text: `latexmk`, `pdflatex`, `bibtex`,
  `pdftocairo` and `synctex` in the PATH. Developed with MiKTeX 24.1.
- Optional, for the AI menu: [Ollama](https://ollama.com), running, with at least
  one model. Tried with version 0.40.26 and `gemma4:12b`.

This is a young project, tried on one Windows computer. The first versions also
ran on Linux; this one has not been tried there, nor on macOS.

## AI

Choose a model with AI > Choose the model..., then right-click an idea:

- **Unblock this idea**, even an empty one: three questions, and openings of sentences
  with `[...]` to fill in. The model writes no facts: you answer
- **Smooth the transition** of an idea that now follows another one: a new first
  sentence
- **Points to discuss**, and **counterarguments and logical weaknesses**
- **Rewrite** the selected text, or all of it
- **An abstract** or **the conclusions**, from the whole article: these two are in
  the AI menu
- **Gaps and logical jumps** and **the central message**, on the whole article with its
  arrows: also in the AI menu
- **Supporting evidence**, among the entries of the `.bib` file that have an
  abstract (or a local PDF in `file = {...}`, as exported by Zotero or JabRef),
  each with a quotation
- **Check citations**, on an idea or a section with `\cite{...}`: compares what you
  attribute to each cited work against its local PDF (via `pdftotext`) or its `.bib`
  abstract, listing contradictions and unconfirmed claims first
- **Check a comparison table**, on a `Table` idea: checks its cells against the other
  ideas and cited sources, and notes citations in the table that no text discusses (also
  shown live among the warnings) or citations in linked texts omitted from the table
- **The reason of an arrow**, or of all those without one: AI > Explain the
  arrow. It is a first draft to correct, not a check: the model finds a reason
  for most wrong arrows too

The answers are proposals, in grey: they are saved in the project, but they are
not in the `.tex`, the PDF or the `.ttl` until you clear the grey. The program
checks that a quotation is in the abstract, and says if rewriting has lost a
citation, a reference, a label or a formula. It cannot check whether an answer is
right: that is for you to judge.

With a model of your computer, your text does not leave it. Ollama can also run
models in the cloud: the list marks them.

## Folders

| Folder or file | What is in it |
| --- | --- |
| `LogicalCompose.bat`, `start.pl` | They start the program |
| `logicalcompose.ini` | Settings |
| `src/` | The program |
| `icons/`, `blueprints/` | The buttons and the projects to start from |
| `examples/` | The example projects and their files |
| `docs/` | The Quick guide |
| `test/` | The tests |
| `evaluation/` | The measures reported in the example article |

Versions are tagged `1.x`: x is the number of the `.lcp` format, written in the
first line of a project. A program reads its own format and the earlier ones.

## Files

| File | What it is |
| --- | --- |
| `NAME.lcp` | A project: a text file with one Prolog fact for each statement |
| `NAME.tex`, `NAME.pdf` | Made from it; changes made there are overwritten |
| `NAME-preamble.tex` | Made once, then yours: packages, class, macros |
| `logicalcompose.ini` | Settings: colours, LaTeX commands, arrow labels and their inverses, templates, PDF window, AI and its prompts |
| `blueprints/*.lcp` | The projects of File > New from blueprint; add your own there |
| `recent-files.txt` | The list of File > Open recent; not in git |

## Known limits

- Changes made by hand in the generated `.tex` are overwritten. The preamble file
  is not.
- Deleting X from A -> X -> B also loses "A before B".
- Citations use BibTeX; a preamble with `biblatex` is not supported.
- Arrows are straight: a long one may pass behind a node.
- There is no autosave.

## Tests

    swipl -g run_tests -t halt test/test_lc.pl
    swipl-win -Depilog=false test/test_gui.pl examples/example.lcp result.txt
    swipl-win -Depilog=false test/test_startup.pl examples/example-article.lcp result.txt

The first one tests the logic and, if there is a LaTeX distribution, the PDF. It
does not need Ollama. The second one drives the real window with simulated mouse
and keyboard, off the screen: leave the computer alone meanwhile, or some tests
may fail. The third one opens a project and checks what the window shows.

## Citation

If you use LogicalCompose, please cite:

Marco Falda, *LogicalCompose: From a Graph of Ideas to an Article*, 2026,
[arXiv:2612.46978](https://doi.org/10.48550/arXiv.2612.46978) (see also `CITATION.cff`).

## Licence

Copyright (C) 2026 Marco Falda

LogicalCompose is free software: you can redistribute it and/or modify it under
the terms of the [GNU General Public License, version 3](LICENSE) only
(`GPL-3.0-only`). It comes without any warranty.

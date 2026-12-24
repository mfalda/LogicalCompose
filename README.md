# LogicalCompose

Arrange the ideas of an article in a graph, and get the linear text in LaTeX.
The graph and the text are two views of the same document: move a node and the
paragraph moves, drag a paragraph and the node follows. A solid arrow from A to
B means that A comes before B, and the program never lets the text break it.

![The graph of the example article](example-article-graph.png)

- Sections, sub-sections, texts, figures, tables, equations and an abstract
- Solid arrows for precedence, dotted ones for any other relation, with labels
- References from a `.bib` file, `\ref` and LaTeX commands from lists while
  typing; figures from an image file, tables from the cells of a spreadsheet
- The paragraphs whose neighbour changed are marked, to be read again
- LaTeX, PDF and Turtle (RDF) output; errors of LaTeX traced to their idea
- A window with the PDF: double-click a place to go to its text, and back

## What it needs

- [SWI-Prolog](https://www.swi-prolog.org) with XPCE, its graphical library.
  Developed with version 11.0.4 on Windows; not tried on other systems.
- For the PDF and the rendered text, a LaTeX distribution with `latexmk`,
  `pdflatex`, `bibtex`, `pdftocairo` and `synctex` in the PATH. Developed with
  [MiKTeX](https://miktex.org) 24.1; its `latexmk` needs Perl.

Without LaTeX, the graph, the texts and the `.tex` still work.

## Start

On Windows, double-click `LogicalCompose.bat`, or drop an `.lcp` file on it. It
looks for `swipl-win` in the PATH, then where SWI-Prolog was installed.

From a command line:

    swipl-win -Depilog=false start.pl example-article.lcp

`example-article.lcp` shows most of what the program can do. The Quick guide is
in the Help menu (F1).

## Files

| File | What it is |
| --- | --- |
| `NAME.lcp` | A project: a text file with one Prolog fact for each statement |
| `NAME.tex`, `NAME.pdf` | Made from it; changes made there are overwritten |
| `NAME-preamble.tex` | Made once, then yours: packages, class, macros |
| `logicalcompose.ini` | Settings: colours, LaTeX commands, arrow labels, templates, AI |

`ROADMAP.md` lists what is done, what is planned and the known limits.

## Tests

    swipl -g run_tests -t halt test_lc.pl
    swipl-win -Depilog=false test_gui.pl example.lcp result.txt

The first one tests the logic and, if there is a LaTeX distribution, the PDF.
The second one drives the real window with simulated mouse and keyboard, off the
screen.

## Licence

Copyright (C) 2026 Marco Falda

LogicalCompose is free software: you can redistribute it and/or modify it under
the terms of the [GNU General Public License, version 3](LICENSE) only
(`GPL-3.0-only`). It comes without any warranty.

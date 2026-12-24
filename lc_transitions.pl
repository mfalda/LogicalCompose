/*  LogicalCompose: paragraphs to read again after a change of order.

    A paragraph is a non-empty idea of kind text. Its neighbour is what the
    reader finds just before it: another paragraph or a heading. Figures and
    tables do not count, because LaTeX moves them, nor do empty ideas. An
    equation counts: it stays where it is.

    lc_session remembers the neighbour that each paragraph had when it was
    last read. While the current one is different, the paragraph is marked.
*/
:- module(lc_transitions,
          [ neighbours/2            % +Doc, -Pairs
          ]).
:- use_module(library(lists)).
:- use_module(lc_model).

%!  neighbours(+Doc, -Pairs)
%   Pairs Id-Neighbour for each paragraph, in text order. Neighbour is 0 for
%   one at the start of the article.

neighbours(Doc, Pairs) :-
    doc_order(Doc, Ids),
    findall(Id-Kind,
            ( member(Id, Ids),
              doc_node(Doc, Id, node(_, Kind, _, Text, _, _)),
              counts(Kind, Text) ),
            Chain),
    findall(Id-Before,
            nextto(Before-_, Id-text, [0-start|Chain]),
            Pairs).

counts(Kind, Text) :-
    memberchk(Kind, [text, equation]),
    !,
    \+ split_string(Text, "", " \t\r\n", [""]).
counts(Kind, _) :-
    \+ float_kind(Kind).

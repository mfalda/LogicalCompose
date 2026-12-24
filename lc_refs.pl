/*  LogicalCompose: which idea refers to a figure, table or formula of another.

    The "ref" arrows are computed from the text (\ref here, \label there) and
    never stored: the text is the only source, so they cannot be out of date.
*/
:- module(lc_refs,
          [ doc_refs/3              % +Doc, -Refs, -Problems
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(pairs)).
:- use_module(lc_model).
:- use_module(lc_bib).

%!  doc_refs(+Doc, -Refs, -Problems)
%
%   Refs is an ordered list of ref(From, To, Labels), at most one for each
%   pair of different ideas. Problems is a list, in text order, of
%   undefined(Id, Label) and duplicate(Id, Label), where Id defines Label
%   again.

doc_refs(Doc, Refs, Problems) :-
    doc_order(Doc, Ids),
    findall(Id-Use,
            ( member(Id, Ids),
              doc_node(Doc, Id, node(_, _, Title, Text, _, _)),
              member(S, [Title, Text]),
              command_arguments(S, ref_or_label, Pairs),
              member(Name-Label, Pairs),
              (   Name == "label" -> Use = label(Label) ; Use = ref(Label) ) ),
            Uses),
    findall(L-Id, member(Id-label(L), Uses), Defs),
    findall((A-B)-L,
            ( member(A-ref(L), Uses), memberchk(L-B, Defs), A \== B ),
            Links0),
    sort(Links0, Links),
    group_pairs_by_key(Links, Groups),
    maplist(group_ref, Groups, Refs),
    findall(P, problem(Uses, Defs, P), Problems0),
    list_to_set(Problems0, Problems).

group_ref((A-B)-Ls, ref(A, B, Ls)).

problem(Uses, Defs, undefined(Id, L)) :-
    member(Id-ref(L), Uses),
    \+ memberchk(L-_, Defs).
problem(_, Defs, duplicate(Id, L)) :-
    append(Before, [L-Id|_], Defs),
    memberchk(L-_, Before).

ref_or_label("label").
ref_or_label("ref").
ref_or_label("eqref").
ref_or_label("pageref").
ref_or_label("autoref").
ref_or_label("nameref").
ref_or_label("vref").
ref_or_label("cref").                       % also \Cref: names are in lower case

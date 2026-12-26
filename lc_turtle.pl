/*  LogicalCompose: export of the graph as Turtle (RDF), for other programs.

    The label of an arrow is the verb of the triple:

        :n1 :defines :n2 .

    A solid arrow also gives ":n1 :before :n2", so that the constraint is not
    lost, whatever its label; a dotted arrow without a label gives
    ":n1 :relatedTo :n2". An idea that refers, with \ref, to a \label in
    another one gives ":n1 :ref :n2". The .lcp file remains the format of the
    program.
*/
:- module(lc_turtle,
          [ export_turtle/2,        % +Doc, +File
            doc_triples/3           % +Doc, +Namespace, -Triples
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(semweb/turtle)).
:- use_module(lc_model).
:- use_module(lc_config).
:- use_module(lc_refs).

rdf_ns('http://www.w3.org/1999/02/22-rdf-syntax-ns#').
rdfs_ns('http://www.w3.org/2000/01/rdf-schema#').
xsd_ns('http://www.w3.org/2001/XMLSchema#').

%!  export_turtle(+Doc, +File)

export_turtle(Doc, File) :-
    config(turtle, namespace, NS),
    doc_triples(Doc, NS, Triples),
    rdf_ns(RDF), rdfs_ns(RDFS), xsd_ns(XSD),
    rdf_save_turtle(File,
                    [ expand(triple_in(Triples)),
                      prefixes([''-NS, rdf-RDF, rdfs-RDFS, xsd-XSD]),
                      silent(true)
                    ]).

triple_in(Triples, S, P, O, _) :-
    member(rdf(S, P, O), Triples).

%!  doc_triples(+Doc, +Namespace, -Triples)
%   Ordered set of rdf(S, P, O)

doc_triples(Doc, NS, Triples) :-
    Doc = doc(_, Arrows, _),
    doc_order(Doc, Ids),
    findall(T, ( nth1(Rank, Ids, Id),
                 doc_node(Doc, Id, Node),
                 node_triple(Node, Rank, NS, T) ), Ts1),
    findall(T, ( member(Arrow, Arrows), arrow_triple(Arrow, NS, T) ), Ts2),
    doc_refs(Doc, Refs, _),
    findall(rdf(S, P, O),
            ( member(ref(A, B, _), Refs),
              node_iri(NS, A, S), node_iri(NS, B, O),
              atom_concat(NS, ref, P) ), Ts3),
    append([Ts1, Ts2, Ts3], Ts),
    sort(Ts, Triples).

node_triple(node(Id, Kind, Title, Text, _, _), Rank, NS, rdf(S, P, O)) :-
    node_iri(NS, Id, S),
    rdf_ns(RDF), rdfs_ns(RDFS), xsd_ns(XSD),
    (   atom_concat(RDF, type, P), class(Kind, Class), atom_concat(NS, Class, O)
    ;   atom_concat(RDFS, label, P), O = literal(A), atom_string(A, Title)
    ;   atom_concat(NS, order, P), O = literal(type(Int, N)),
        atom_concat(XSD, integer, Int), atom_number(N, Rank)
    ;   Text \== "",
        atom_concat(NS, text, P), O = literal(A), atom_string(A, Text)
    ).

class(abstract,   'Abstract').
class(section,    'Section').
class(subsection, 'Subsection').
class(text,       'Text').
class(figure,     'Figure').
class(table,      'Table').
class(equation,   'Equation').

arrow_triple(arrow(A, B, Style, Label), NS, rdf(S, P, O)) :-
    node_iri(NS, A, SA),
    node_iri(NS, B, SB),
    (   Style == solid,
        S = SA, atom_concat(NS, before, P), O = SB
    ;   Label == "", Style == dotted,
        S = SA, atom_concat(NS, relatedTo, P), O = SB
    ;   Label \== "",
        verb(Label, Verb),
        atom_concat(NS, Verb, V),
        (   S = SA, P = V, O = SB
        ;   rdfs_ns(RDFS),                  % the label as it was written
            S = V, atom_concat(RDFS, label, P), O = literal(L),
            atom_string(L, Label)
        )
    ).

node_iri(NS, Id, IRI) :-
    format(atom(IRI), '~wn~d', [NS, Id]).

%   "is required by" becomes isRequiredBy. A name with a meaning of its own
%   gets a final "_": otherwise a dotted arrow labelled "before" would look
%   like a constraint.

verb(Label, Verb) :-
    string_codes(Label, Cs0),
    maplist(letter_or_space, Cs0, Cs1),
    string_codes(S, Cs1),
    split_string(S, " ", " ", Ws0),
    exclude(==(""), Ws0, Ws),
    (   Ws = [W|Rest]
    ->  first_letter(downcase_atom, W, V1),
        maplist(first_letter(upcase_atom), Rest, Vs),
        atomic_list_concat([V1|Vs], V)
    ;   V = relation
    ),
    (   ( reserved(V) ; atom_concat(n, D, V), atom_number(D, _) )
    ->  atom_concat(V, '_', Verb)
    ;   sub_atom(V, 0, 1, _, C), char_type(C, digit)
    ->  atom_concat('_', V, Verb)
    ;   Verb = V
    ).

letter_or_space(C, C) :- code_type(C, alnum), !.
letter_or_space(_, 0'\s).

first_letter(Case, W, V) :-
    sub_atom(W, 0, 1, _, C0),
    sub_atom(W, 1, _, 0, Rest),
    call(Case, C0, C),
    atom_concat(C, Rest, V).

reserved(before).
reserved(relatedTo).
reserved(order).
reserved(text).
reserved(ref).

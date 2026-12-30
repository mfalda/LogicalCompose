/*  LogicalCompose: questions about an idea to a model of Ollama.

    Ollama is a program that runs language models on this computer. It is
    reached at the address in logicalcompose.ini, through its own protocol
    (https://github.com/ollama/ollama/blob/main/docs/api.md). Nothing here
    installs it, starts it or downloads a model.

    An answer is asked for as JSON with a given schema, so that it can be
    checked, and becomes the text of a proposal: see lc_session. What a model
    writes is an opinion, never a fact: nobody has checked it.

    The calls wait for the answer: use them in a thread of their own.
*/
:- module(lc_ai,
          [ ai_models/1, % -Models
            ai_command/3, % ?Command, ?MenuText, ?ArrowLabel
            ai_question/6, % +Command, +Doc, +ArticleTitle, +Id, +About, -Question
            block_cited_keys/3, % +Doc, +Id, -Keys
            block_plain_text/3, % +Doc, +Id, -Text
            first_sentence/3, % +Text, -Start, -Sentence
            ai_article_command/2, % ?Command, ?MenuText
            ai_article_question/4, % +Command, +Doc, +ArticleTitle, -Question
            ai_review_question/5, % +Command, +Doc, +Shown, +ArticleTitle, -Question
            ai_why_question/4, % +Doc, +ArticleTitle, +Arrow, -Question
            ai_ask/4, % +Model, +Question, :Continue, -Answer
            ai_error/2 % +Error, -Message; fails if unknown
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(readutil)).
:- use_module(library(pairs)).
:- use_module(library(aggregate)).
:- use_module(library(http/http_open)).
:- use_module(library(json)).
:- use_module(library(dcg/basics), [digits//1, string_without//2]).
:- use_module(lc_model).
:- use_module(lc_config).
:- use_module(lc_insert).
:- use_module(lc_bib).
:- use_module(lc_syntax).
:- use_module(lc_latex).
:- use_module(lc_variables).
:- use_module(lc_session).
:- use_module(lc_links).
:- use_module(lc_transitions).

:- meta_predicate ai_ask(+, +, 0, -).

%   ai_command(Command, MenuText, ArrowLabel)
%   The prompt of each command is in the [ai] section of the .ini. ArrowLabel
%   is none for those whose answer is not a new idea.

ai_command(unblock,  "AI: unblock this idea, with questions",         none).
ai_command(points,   "AI: suggest points to discuss",                "suggests").
ai_command(critique, "AI: counterarguments and logical weaknesses",  "attacked by").
ai_command(rewrite,  "AI: rewrite the selected text, or all of it",  none).
ai_command(smooth,   "AI: smooth the transition from the text before", none).
ai_command(evidence, "AI: supporting evidence in the .bib",          "supported by").
ai_command(citations, "AI: check the citations of this idea", "checked by").
ai_command(matrix, "AI: check this table against the texts", "checked by").

%   The ones about the whole article, whose answer has no arrow

ai_article_command(abstract,    "create an abstract").
ai_article_command(conclusions, "create the conclusions").
ai_article_command(gaps,        "find gaps and logical jumps").
ai_article_command(message,     "check the central message").

%!  ai_models(-Models)
%   List of model(Name, Where) that can write text, the ones of this computer
%   first, by name. Where is local, or cloud for a model that Ollama runs elsewhere:
%   the text would leave this computer.

ai_models(Models) :-
    address('/api/tags', URL),
    setup_call_cleanup(
        http_open(URL, In, [status_code(Code), timeout(10)]),
        ( check_status(Code, In), json_read_dict(In, Reply) ),
        close(In)),
    get_dict(models, Reply, All),
    findall(N-W, ( member(M, All), writes(M), where(M, W),
                   get_dict(name, M, Name), atom_string(N, Name) ), Pairs0),
    sort(1, @=<, Pairs0, Pairs),
    findall(model(N, W), ( member(W, [local, cloud]), member(N-W, Pairs) ), Models).

writes(M) :-
    (   get_dict(capabilities, M, Cs), is_list(Cs)
    ->  memberchk("completion", Cs)
    ;   true                                    % an older Ollama
    ).

where(M, cloud) :-
    (   member(Key, [remote_host, remote_model]),
        get_dict(Key, M, V), V \== "", V \== null
    ;   get_dict(name, M, Name), sub_string(Name, _, _, 0, "cloud")
    ),
    !.
where(_, local).

address(Path, URL) :-
    config(ai, address, Address0),
    (   atom_concat(Address, /, Address0) -> true ; Address = Address0 ),
    atom_concat(Address, Path, URL).

check_status(200, _) :- !.
check_status(Code, In) :-
    read_string(In, _, Body),
    (   catch(atom_json_dict(Body, Dict, []), _, fail),
        is_dict(Dict), get_dict(error, Dict, Msg)
    ->  true
    ;   Msg = Body
    ),
    throw(ai(refused(Code, Msg))).

%!  ai_question(+Command, +Doc, +ArticleTitle, +Id, +About, -Question)
%   Question is question(Command, About, Prompts, Schema). About is
%   passage(Text), the one to rewrite; abstracts(Pairs), from bib_abstracts/2,
%   where to look for evidence; or none. In the question, that of unblock is
%   idea(Text), all that the model has been told. Schema is none if the answer is not JSON: LaTeX would
%   have to double its backslashes there, and models forget it.

ai_question(unblock, Doc, Title, Id, _, question(unblock, idea(Told), [Prompt], Schema)) :-
    !,
    config(ai, unblock, Task),
    schema(unblock, Schema),
    article_part(Doc, Title, Id, Part),
    surroundings(Doc, Id, Around),
    string_concat(Part, Around, Told),
    format(string(Prompt), "~w~n~n~w", [Told, Task]).
ai_question(smooth, Doc, Title, Id, passage(Sentence),
            question(smooth, passage(Sentence), [Prompt], none)) :-
    !,
    config(ai, smooth, Task),
    neighbours(Doc, Pairs),
    memberchk(Id-Before, Pairs),
    before(Doc, Before, Comes),
    doc_node(Doc, Id, node(_, _, Name, Text0, _, _)),
    with_definitions(Text0, Text),
    about(passage(Sentence), 0, Passage),
    format(string(Prompt), "Title of the article: ~w~n~n~w~n~n\c
                            Then comes the text of the idea \"~w\", in LaTeX:~n<<<~n~w~n>>>~n~n~w~w",
           [Title, Comes, Name, Text, Passage, Task]).
ai_question(citations, Doc, Title, Id, sources(Sources),
            question(citations, sources(ClaimPlain, Sources), Prompts, Schema)) :-
    !,
    config(ai, citations, Task),
    schema(citations, Schema),
    article_part(Doc, Title, Id, Part),
    block_plain_text(Doc, Id, ClaimPlain),
    string_length(Part, Used),
    findall(Prompt,
            ( about_sources(Sources, Used, More),
              format(string(Prompt), "~w~n~n~w~w", [Part, More, Task]) ),
            Prompts),
    Prompts = [_|_].
ai_question(matrix, Doc0, Title, Id, matrix(Shown, Sources),
            question(matrix, matrix(TablePlain, Ideas, Sources, Undiscussed, Omitted), [Prompt], Schema)) :-
    !,
    config(ai, matrix, Task),
    schema(matrix, Schema),
    doc_node(Doc0, Id, node(_, 'table', TableTitle, TableText0, _, _)),
    without_comments(TableText0, TableClean),
    with_values(TableTitle, TVal),
    with_values(TableClean, BVal),
    format(string(TablePlain), "~w~n~w", [TVal, BVal]),
    matrix_ideas(Doc0, Id, Shown, Ideas, IdeasText),
    table_citation_gaps(Doc0, Id, TableTitle, TableClean, Ideas, Undiscussed, Omitted),
    with_definitions(TableClean, TableDefs),
    matrix_sources_text(Sources, SourcesText),
    format(string(Prompt),
           "Title of the article: ~w~n~n\c
            The table in question, with caption \"~w\", in LaTeX:~n<<<~n~w~n>>>~n~n\c
            The other ideas of the article, each with its number, in LaTeX:~n<<<~n~w~n>>>~n~n~w~w",
           [Title, TableTitle, TableDefs, IdeasText, SourcesText, Task]).
ai_question(Command, Doc, Title, Id, About, question(Command, About, Prompts, Schema)) :-
    config(ai, Command, Task),
    schema(Command, Schema),
    article_part(Doc, Title, Id, Part),
    string_length(Part, Used),
    findall(Prompt,
            ( about(About, Used, More),
              format(string(Prompt), "~w~n~n~w~w", [Part, More, Task]) ),
            Prompts).

%!  ai_article_question(+Command, +Doc, +ArticleTitle, -Question) is semidet.
%
%   The model gets the LaTeX of the whole article, but for the part of the same
%   kind that it already has, if any. Fails if nothing is left. Doc is without
%   the proposals.

ai_article_question(Command, Doc0, Title, question(Command, article(Body), [Prompt], none)) :-
    memberchk(Command, [abstract, conclusions]),
    doc_order(Doc0, Ids),
    findall(I, ( member(Id, Ids), doc_node(Doc0, Id, node(_, Kind, T, _, _, _)),
                 same_part(Command, Kind, T),
                 \+ in_abstract(Doc0, Id),
                 block(Doc0, Id, Block), member(I, Block) ), Is0),
    sort(Is0, Is),
    foldl(delete_idea, Is, Doc0, Doc),
    Doc = doc([_|_], _, _),
    doc_body(Doc, Body0),
    split_string(Body0, "\n", "", Lines0),
    exclude(node_comment, Lines0, Lines),
    atomic_list_concat(Lines, '\n', Body1),
    trim(Body1, Body2),
    with_definitions(Body2, Body),
    config(ai, Command, Task),
    format(string(Prompt), "Title of the article: ~w~n~nThe article, in LaTeX:~n<<<~n~w~n>>>~n~n~w",
           [Title, Body, Task]).

%!  ai_review_question(+Command, +Doc, +Shown, +ArticleTitle, -Question) is semidet.
%
%   What a reviewer needs: the ideas in order, each with its number, and the
%   arrows. Doc is without the proposals; Shown are the Ids in the order of the
%   window, which gives the numbers. The abstract is left out: it says things
%   before they are explained, and repeats them, as it should. So are the
%   comments. Fails if nothing is left. Alone are the numbers of the texts that no
%   arrow links to the others.

ai_review_question(Command, Doc0, Shown, Title,
                   question(Command, review(Ideas, Alone), [Prompt], Schema)) :-
    doc_order(Doc0, Ids0),
    findall(I, ( member(I, Ids0),
                 ( doc_node(Doc0, I, node(_, abstract, _, _, _, _)) -> true ; in_abstract(Doc0, I) ) ), Out),
    foldl(delete_idea, Out, Doc0, Doc),
    doc_order(Doc, Ids),
    findall(idea(N, Id, Kind, T, Text),
            ( member(Id, Ids), nth1(N, Shown, Id),
              doc_node(Doc, Id, node(_, Kind, T, Text0, _, _)),
              without_comments(Text0, Text1),
              with_values(Text1, Text) ), Ideas),
    \+ \+ ( member(idea(_, _, _, _, S), Ideas), S \== "" ),
    findall(P, ( member(idea(N, _, Kind, T, Text), Ideas),
                 ( Text == "" -> Say = "(no text)" ; Say = Text ),
                 format(string(P), "[~d] ~w \"~w\"~n~w", [N, Kind, T, Say]) ), Ps),
    atomic_list_concat(Ps, '\n\n', Body0),
    with_definitions(Body0, Body),
    Doc = doc(_, Arrows, _),
    findall(L, ( member(arrow(A, B, Style, Label), Arrows),
                 memberchk(idea(NA, A, _, _, _), Ideas), memberchk(idea(NB, B, _, _, _), Ideas),
                 ( Style == solid -> Means = "comes before" ; Means = "is related to" ),
                 format(string(L), "[~d] ~w [~d]: \"~w\"", [NA, Means, NB, Label]) ), Ls),
    ( Ls == [] -> Links = "none" ; atomic_list_concat(Ls, '\n', Links) ),
    findall(N, ( member(idea(N, Id, Kind, _, S), Ideas), S \== "", memberchk(Kind, [text, equation]),
                 \+ ( member(arrow(A, B, _, _), Arrows), memberchk(Id, [A, B]) ) ), Alone),
    config(ai, Command, Task),
    schema(Command, Schema),
    known(Command, Ideas, Known),
    format(string(Prompt), "Title of the article: ~w~n~nIts ideas in order, each with its number, in LaTeX:~n\c
                            <<<~n~w~n>>>~n~nThe arrows that the author has drawn:~n~w~n~n~w~w",
           [Title, Body, Links, Known, Task]).

%   What the program can tell the model, instead of asking for it

known(gaps, Ideas, S) :-
    abbreviations(Ideas, S).
known(message, Ideas, S) :-
    introduction(Ideas, Intro),
    findall(N, member(idea(N, _, _, _, _), Intro), Ns),
    atomic_list_concat(Ns, ', ', L),
    format(string(S), "The introduction is made of these ideas only: ~w~n~n", [L]).

%   The program finds the abbreviations, that is the words in capitals: on a long
%   article a model overlooks them. It is asked only which ones are explained.

abbreviations(Ideas, S) :-
    findall(W, ( member(idea(_, _, _, _, Text), Ideas), capitals(Text, W) ), Ws0),
    list_to_set(Ws0, Ws),
    (   Ws == []
    ->  L = "none"
    ;   atomic_list_concat(Ws, ', ', L)
    ),
    format(string(S), "Its abbreviations: ~w~n~n", [L]).

capitals(Text, W) :-
    split_string(Text, " \t\n~.,;:!?()[]{}'`\"/-=", "", Ws),
    member(W, Ws),
    string_length(W, N), N >= 2, N =< 8,
    string_codes(W, Cs),
    forall(member(C, Cs), ( code_type(C, upper) ; code_type(C, digit) )),
    aggregate_all(count, ( member(C, Cs), code_type(C, upper) ), Caps), Caps >= 2.

%   With the value in the place of a variable: a model quotes what it reads, and
%   would write the value anyway

with_values(Text0, Text) :-
    session_variables(Variables),
    foldl(value_for, Variables, Text0, Text).

value_for(variable(Name, 0, Value), Text0, Text) :-
    !,
    value_in(Name, Value, Text0, Text).
value_for(_, Text, Text).

without_comments(Text0, Text) :-
    split_string(Text0, "\n", "\r", Lines0),
    exclude(is_comment, Lines0, Lines),
    atomic_list_concat(Lines, '\n', A),
    trim(A, Text).

is_comment(Line) :-
    split_string(Line, "", " \t", [L]),
    comment_line(L).

%!  ai_why_question(+Doc, +ArticleTitle, +Arrow, -Question)
%
%   Why an arrow is there, one arrow at a time. A model finds a reason for
%   anything if it is only asked for one: here it may also say that there is
%   none, or that the arrow should go the other way.

ai_why_question(Doc, Title, arrow(A, B, Style, Label),
                question(why, none, [Prompt], Schema)) :-
    whole_idea(Doc, A, TA),
    whole_idea(Doc, B, TB),
    (   Style == solid
    ->  Means = "it claims that the reader needs the first idea before the second one"
    ;   Means = "it claims that the two ideas are related, but not that one comes first"
    ),
    ( Label == "" -> L = "It has no label" ; format(string(L), "Its label is \"~w\", read from the first idea to the second", [Label]) ),
    config(ai, why, Task),
    format(string(Prompt), "Title of the article: ~w~n~nFirst idea, ~w~n~nSecond idea, ~w~n~n\c
                            An arrow goes from the first idea to the second: ~w. ~w.~n~n~w",
           [Title, TA, TB, Means, L, Task]),
    String = _{type:string},
    Schema = _{ type:object, required:[reason, verdict],
                properties:_{ reason:String,
                              verdict:_{type:string, enum:["clear", "none", "reverse"]} } }.

%   A heading has little text: the names of what is under it say more

whole_idea(Doc, Id, S) :-
    doc_node(Doc, Id, node(_, Kind, Title, Text0, _, _)),
    block(Doc, Id, [_|Under]),
    findall(T, ( member(I, Under), doc_node(Doc, I, node(_, _, T, _, _, _)) ), Ts),
    (   Ts == []
    ->  Text = Text0
    ;   atomic_list_concat(Ts, '; ', Names),
        format(string(Text), "~w~nUnder this heading: ~w", [Text0, Names])
    ),
    format(string(S), "a ~w called \"~w\":~n<<<~n~w~n>>>", [Kind, Title, Text]).

same_part(abstract, abstract, _).
same_part(conclusions, Kind, Title) :-
    memberchk(Kind, [section, subsection]),
    string_lower(Title, T),
    member(Start, ["conclu", "schluss", "fazit"]),
    string_concat(Start, _, T),
    !.

delete_idea(Id, Doc0, Doc) :-
    delete_node(Doc0, Id, Doc).

node_comment(Line) :-
    string_concat("% [node ", _, Line).

about(none, _, "").
about(passage(Text), _, More) :-
    format(string(More), "The passage:~n<<<~n~w~n>>>~n~n", [Text]).
about(abstracts(Pairs), Used, More) :-
    findall(S, ( member(ref(Key, _, _, Title, _)-Abstract, Pairs), Abstract \== "",
                 format(string(S), "[~w] ~w~n~w~n~n", [Key, Title, Abstract]) ), Ss),
    config(ai, context, Context),
    Room is max(1000, Context*2-Used),      % letters, see below
    groups(Ss, Room, Groups),
    member(Group, Groups),
    atomic_list_concat(["Abstracts, each after its key in brackets:\n\n"|Group], More).

%   More abstracts than the model can hold are asked about a group at a time:
%   none is left out. A token is about four letters of English, but fewer in
%   other languages; counting two for each also leaves room for the answer.

groups([], _, []).
groups([S|Ss], Room, [[S|G]|Gs]) :-
    string_length(S, L),
    Left is Room-L,
    group(Ss, Left, G, Rest),
    groups(Rest, Room, Gs).

group([S|Ss], Left0, [S|G], Rest) :-
    string_length(S, L),
    Left is Left0-L,
    Left >= 0,
    !,
    group(Ss, Left, G, Rest).
group(Rest, _, [], Rest).

schema(points, Schema)   :- list_schema([points], 2, Schema).
schema(critique, Schema) :- list_schema([counterarguments, weaknesses], 0, Schema).
schema(rewrite, none).
schema(unblock, _{ type:object, required:[questions, openings],
                   properties:_{questions:Questions, openings:Openings} }) :-
    Questions = _{type:array, minItems:3, maxItems:3, items:_{type:string}},
    Openings = _{type:array, minItems:2, maxItems:3, items:_{type:string}}.
schema(evidence, _{type:object, required:[evidence], properties:_{evidence:List}}) :-
    List = _{type:array, items:Item},
    Item = _{ type:object, required:[key, quote, reason],
              properties:_{ key:_{type:string}, quote:_{type:string},
                            reason:_{type:string} } }.
schema(citations, _{type:object, required:[citations], properties:_{citations:List}}) :-
    S = _{type:string},
    Verdict = _{type:string, enum:["supported", "unsure", "contradicted"]},
    Item = _{type:object, required:[key, claim, verdict, quote, reason],
             properties:json([key=S, claim=S, verdict=Verdict, quote=S, reason=S])},
    List = _{type:array, maxItems:24, items:Item}.
schema(matrix, _{type:object, required:[mismatches], properties:_{mismatches:List}}) :-
    S = _{type:string},
    Where = _{type:string, enum:["idea", "reference"]},
    Item = _{type:object, required:[cell, where, idea, key, quote, reason],
             properties:json([cell=S, where=Where, idea=_{type:integer}, key=S, quote=S, reason=S])},
    List = _{type:array, maxItems:16, items:Item}.

schema(gaps, _{ type:object, required:[why_method, limits, abbreviations, promises, findings],
                properties:json([ why_method=N, limits=N, abbreviations=Short,
                                  promises=Promises, findings=List ]) }) :-
    N = _{type:integer},
    Promises = _{ type:array, maxItems:12,
                  items:_{ type:object, required:[idea, quote, answered_in],
                           properties:json([idea=N, quote=_{type:string}, answered_in=N]) } },
    Short = _{ type:array, maxItems:20,
               items:_{ type:object, required:[name, common, words],
                        properties:json([name=_{type:string}, common=_{type:boolean}, words=_{type:string}]) } },
    List = _{type:array, maxItems:12, items:Item},
    findall(K, gap_kind(K, _), Kinds),
    Fields = [ kind=_{type:string, enum:Kinds}, idea=_{type:integer}, quote=_{type:string},
               missing=_{type:string}, found_in=_{type:integer} ],
    Item = _{ type:object, required:[kind, idea, quote, missing, found_in], properties:json(Fields) }.

schema(message, _{ type:object,
                   required:[message, respect, out_of_focus, idea, quote, stated],
                   properties:json([ message=S, respect=S, out_of_focus=Out, idea=_{type:integer}, quote=S,
                                     stated=_{type:string, enum:["claim", "question", "subject", "no"]} ]) }) :-
    S = _{type:string},
    Out = _{type:array, maxItems:8, items:Item},
    Item = _{ type:object, required:[idea, reason, advice],
              properties:json([idea=_{type:integer}, reason=S, advice=_{type:string, enum:["cut", "keep"]}]) }.

%   Steps that every article needs; the abbreviations and the promises are asked
%   about in the same way. Models do not notice that something is not there, but
%   they do if they are asked where it is.

step(why_method, "No idea says why this method is a good choice").
step(limits,     "No idea says what the limits of the work are").

gap_kind("prerequisite", "Used before it is explained").
gap_kind("echo",         "Never taken up again").
gap_kind("move",         "Something is missing").

%   An object with these lists of strings, each with at least Min of them

list_schema(Names, Min, _{type:object, required:Names, properties:Ps}) :-
    findall(Name-_{type:array, minItems:Min, maxItems:8, items:_{type:string}},
            member(Name, Names), Pairs),
    dict_create(Ps, _, Pairs).

%   What the model is told: the titles of all the ideas, and the text of the
%   one in question. For a heading, the text is that of all its ideas.

article_part(Doc, Title, Id, Part) :-
    doc_order(Doc, Ids),
    findall(L, ( member(I, Ids), outline(Doc, Id, I, L) ), Ls),
    atomic_list_concat(Ls, '\n', Outline),
    doc_node(Doc, Id, node(_, _, Name, _, _, _)),
    block(Doc, Id, Block),
    findall(S, ( member(I, Ids), memberchk(I, Block),
                 doc_node(Doc, I, node(_, _, _, S, _, _)), S \== "" ), Ss),
    atomic_list_concat(Ss, '\n\n', Text0),
    (   Text0 == '' -> Text = '(no text yet)' ; with_definitions(Text0, Text) ),
    format(string(Part),
           "Title of the article: ~w~n~nIts parts, in order:~n~w~n~n\c
            The idea in question is \"~w\". Its text, in LaTeX:~n<<<~n~w~n>>>",
           [Title, Outline, Name, Text]).

%!  block_cited_keys(+Doc, +Id, -Keys)
%   Citation keys in Id (or in all ideas under Id, when Id is a heading)

block_cited_keys(Doc, Id, Keys) :-
    doc_order(Doc, Ids),
    block(Doc, Id, Block),
    findall(K,
            ( member(I, Ids), memberchk(I, Block),
              doc_node(Doc, I, node(_, _, T, S, _, _)),
              without_comments(S, Clean),
              member(Part, [T, Clean]),
              cited_keys(Part, Ks),
              member(K, Ks), K \== "*" ),
            Ks0),
    list_to_set(Ks0, Keys).

%!  block_plain_text(+Doc, +Id, -Text)
%   Titles and texts of Id's block, with variable values expanded

block_plain_text(Doc, Id, Text) :-
    doc_order(Doc, Ids),
    block(Doc, Id, Block),
    findall(S,
            ( member(I, Ids), memberchk(I, Block),
              doc_node(Doc, I, node(_, _, T0, S0, _, _)),
              without_comments(S0, S1),
              with_values(T0, T), with_values(S1, V),
              format(string(S), "~w~n~w", [T, V]) ),
            Ss),
    atomic_list_concat(Ss, '\n\n', A),
    atom_string(A, Text).

about_sources(Sources, Used, More) :-
    findall(S,
            ( member(source(ref(Key, _, _, RefTitle, _), Kind, Body, _), Sources),
              Kind \== none, Body \== "",
              ( Kind == pdf -> Origin = "from local PDF" ; Origin = "abstract only" ),
              format(string(S), "[~w] ~w (~w)~n~w~n~n", [Key, RefTitle, Origin, Body]) ),
            Ss),
    Ss = [_|_],
    config(ai, context, Context),
    Room is max(1000, Context*2-Used),
    groups(Ss, Room, Groups),
    member(Group, Groups),
    atomic_list_concat(["Cited source texts, each after its key in brackets:\n\n"|Group], More).

matrix_ideas(Doc0, TableId, Shown, Ideas, IdeasText) :-
    doc_order(Doc0, Ids0),
    findall(I,
            ( member(I, Ids0),
              ( I == TableId
              ; doc_node(Doc0, I, node(_, abstract, _, _, _, _))
              ; in_abstract(Doc0, I) ) ),
            Out),
    foldl(delete_idea, Out, Doc0, Doc),
    doc_order(Doc, Ids),
    findall(idea(N, NodeId, Kind, T, ValText),
            ( member(NodeId, Ids),
              ( nth1(N, Shown, NodeId) -> true ; nth1(N, Ids0, NodeId) ),
              doc_node(Doc, NodeId, node(_, Kind, T, Text0, _, _)),
              without_comments(Text0, Text1),
              with_values(Text1, ValText) ),
            Ideas),
    findall(P,
            ( member(idea(N, _, Kind, T, ValText), Ideas),
              ( ValText == "" -> Say = "(no text)" ; Say = ValText ),
              format(string(P), "[~d] ~w \"~w\"~n~w", [N, Kind, T, Say]) ),
            Ps),
    ( Ps == [] -> IdeasText0 = "(no other ideas)" ; atomic_list_concat(Ps, '\n\n', IdeasText0) ),
    with_definitions(IdeasText0, IdeasText).

matrix_sources_text(Sources, Text) :-
    findall(S,
            ( member(source(ref(Key, _, _, RefTitle, _), Kind, Body0, _), Sources),
              Kind \== none, Body0 \== "",
              ( Kind == pdf -> Origin = "from local PDF" ; Origin = "abstract only" ),
              ( string_length(Body0, L), L > 4000 -> sub_string(Body0, 0, 4000, _, Body) ; Body = Body0 ),
              format(string(S), "[~w] ~w (~w)~n~w~n~n", [Key, RefTitle, Origin, Body]) ),
            Ss),
    ( Ss == []
    -> Text = ""
    ; atomic_list_concat(["Source texts for the works cited in the table:\n\n"|Ss], A),
        atom_string(A, Text)
    ).

table_citation_gaps(Doc, TableId, TableTitle, TableText, Ideas, Undiscussed, Omitted) :-
    findall(K, ( member(S, [TableTitle, TableText]), cited_keys(S, Ks), member(K, Ks), K \== "*" ), TKs0),
    list_to_set(TKs0, TableKeys),
    findall(K,
            ( member(idea(_, _, Kind, T, S), Ideas), Kind \== 'table',
              member(P, [T, S]), cited_keys(P, Ks), member(K, Ks), K \== "*" ),
            PKs0),
    list_to_set(PKs0, ProseKeys),
    findall(K, ( member(K, TableKeys), \+ memberchk(K, ProseKeys) ), Undiscussed),
    linked_to_table(Doc, TableId, Ideas, LinkedIds),
    findall(K,
            ( member(idea(_, NodeId, Kind, T, S), Ideas), Kind \== 'table',
              memberchk(NodeId, LinkedIds),
              member(P, [T, S]), cited_keys(P, Ks), member(K, Ks), K \== "*",
              \+ memberchk(K, TableKeys) ),
            OKs0),
    list_to_set(OKs0, Omitted).

linked_to_table(Doc, TableId, Ideas, LinkedIds) :-
    Doc = doc(_, Arrows, _),
    ( doc_label(Doc, TableId, Label) -> true ; Label = "" ),
    findall(RefId,
            ( Label \== "",
              member(idea(_, RefId, _, T, S), Ideas),
              member(P, [T, S]),
              command_arguments(P, is_ref_cmd, Pairs),
              member(_-Label, Pairs) ),
            RefIds0),
    list_to_set([TableId|RefIds0], AnchorIds),
    findall(Other,
            ( member(Anchor, AnchorIds),
              ( Other = Anchor
              ; member(arrow(Other, Anchor, _, _), Arrows)
              ; member(arrow(Anchor, Other, _, _), Arrows) ) ),
            Ids0),
    sort(Ids0, LinkedIds).

is_ref_cmd(Name) :-
    once(sub_string(Name, _, _, _, "ref")).

%   What is around an idea that may have no text yet: its headings, its note and
%   the ideas at the other end of its arrows

surroundings(Doc, Id, Text) :-
    Doc = doc(_, Arrows, _),
    doc_order(Doc, Ids),
    findall(S, ( member(H, Ids), H \== Id, block(Doc, H, Block), memberchk(Id, Block),
                 doc_node(Doc, H, node(_, Kind, T, _, _, _)),
                 format(string(S), "It is in the ~w \"~w\".", [Kind, T]) ), Above),
    findall(S, ( node_note(Doc, Id, Note),
                 format(string(S), "A note of the author on it:~n<<<~n~w~n>>>", [Note]) ), Notes),
    findall(S, ( member(arrow(A, B, _, Label), Arrows),
                 (   B == Id -> Other = A, Way = "An arrow comes to it from"
                 ;   A == Id -> Other = B, Way = "An arrow goes from it to"
                 ),
                 whole_idea(Doc, Other, Idea),
                 ( Label == "" -> L = "" ; format(string(L), " (the arrow says \"~w\")", [Label]) ),
                 format(string(S), "~w~w ~w", [Way, L, Idea]) ), Linked),
    append([Above, Notes, Linked], Parts),
    (   Parts == []
    ->  Text = ""
    ;   atomic_list_concat([""|Parts], '\n\n', Text)
    ).

%   What the reader has just read, see lc_transitions

before(_, 0, "This idea opens the article: nothing comes before it.") :- !.
before(Doc, Id, S) :-
    doc_node(Doc, Id, node(_, Kind, Title, Text0, _, _)),
    ending(Text0, End),
    (   memberchk(Kind, [text, equation])
    ->  format(string(S), "What the reader has just read ends so:~n<<<~n~w~n>>>", [End])
    ;   format(string(S), "What the reader has just read is the heading \"~w\".~n<<<~n~w~n>>>", [Title, End])
    ).

%   The last paragraph or, of a long one, its last words

ending(Text0, End) :-
    trim(Text0, Text),
    split_string(Text, "\n", " \t\r", Lines0),
    exclude(comment_line, Lines0, Lines),
    ( append(_, [""|Last], Lines), \+ memberchk("", Last) -> true ; Last = Lines ),
    atomic_list_concat(Last, '\n', P0),
    atom_string(P0, P),
    string_length(P, L),
    (   L =< 800
    ->  End = P
    ;   B is L-800,
        sub_string(P, B, 800, 0, P1),
        once(sub_string(P1, _, _, A, " ")),
        sub_string(P1, _, A, 0, P2),
        string_concat("... ", P2, End)
    ).

comment_line(Line) :-
    sub_string(Line, 0, 1, _, "%").

%!  first_sentence(+Text, -Start, -Sentence) is semidet.
%
%   Fails if Text does not begin with a sentence, but with a list, a formula or
%   nothing. There is no splitter of sentences in the libraries of SWI-Prolog:
%   this one looks for a full stop, or the like, before a blank and something
%   that is not a small letter, outside braces and formulas, and not after an
%   abbreviation. If it is wrong, the grey passage shows how much it took.

first_sentence(Text, Start, Sentence) :-
    string_codes(Text, Cs0),
    skip_blank(Cs0, 0, Cs, Start),
    Cs = [_|_],
    \+ ( member(P, [`\\begin`, `\\[`, `$$`]), append(P, _, Cs) ),
    sentence_length(Cs, 0, text, [], 0, L),
    sub_string(Text, Start, L, _, Sentence).

skip_blank([0'%|Cs0], N0, Cs, N) :-
    !,
    ( append(Comment, [0'\n|Cs1], Cs0) -> true ; Comment = Cs0, Cs1 = [] ),
    length(Comment, L),
    N1 is N0+L+2,
    skip_blank(Cs1, N1, Cs, N).
skip_blank([C|Cs0], N0, Cs, N) :-
    code_type(C, space),
    !,
    N1 is N0+1,
    skip_blank(Cs0, N1, Cs, N).
skip_blank(Cs, N, Cs, N).

%   sentence_length(Codes, Depth, Mode, WordReversed, Length0, Length)

sentence_length([], _, _, _, L, L).
sentence_length([0'\n|Cs], _, _, _, L, L) :-   % the end of the paragraph
    blank_line(Cs),
    !.
sentence_length([0'\\, C|Cs], D, M, W, L0, L) :-
    !,
    L1 is L0+2,
    sentence_length(Cs, D, M, [C, 0'\\|W], L1, L).
sentence_length([0'$|Cs], D, M0, _, L0, L) :-
    !,
    ( M0 == text -> M = maths ; M = text ),
    L1 is L0+1,
    sentence_length(Cs, D, M, [], L1, L).
sentence_length([C|Cs], D0, text, W, L0, L) :-
    memberchk(C, `{}`),
    !,
    ( C == 0'{ -> D is D0+1 ; D is D0-1 ),
    L1 is L0+1,
    sentence_length(Cs, D, text, [C|W], L1, L).
sentence_length([C|Cs], 0, text, W, L0, L) :-
    memberchk(C, `.?!`),
    \+ ( C == 0'., abbreviation(W) ),
    closing(Cs, Rest, 0, N),
    ends_here(Rest),
    !,
    L is L0+1+N.
sentence_length([C|Cs], D, M, W0, L0, L) :-
    ( code_type(C, space) -> W = [] ; W = [C|W0] ),
    L1 is L0+1,
    sentence_length(Cs, D, M, W, L1, L).

blank_line([]).
blank_line([0'\n|_]) :- !.
blank_line([C|Cs]) :- code_type(C, space), blank_line(Cs).

closing([C|Cs], Rest, N0, N) :-
    memberchk(C, `'")`),
    !,
    N1 is N0+1,
    closing(Cs, Rest, N1, N).
closing(Rest, Rest, N, N).

ends_here([]).
ends_here([S|Cs]) :-
    code_type(S, space),
    \+ ( append(Blanks, [C|_], Cs), forall(member(B, Blanks), code_type(B, space)),
         \+ code_type(C, space), code_type(C, lower) ).

abbreviation(Reversed) :-
    reverse(Reversed, Cs0),
    ( append(_, [C1|Cs1], Cs0), memberchk(C1, `(~`), \+ ( member(C, Cs1), memberchk(C, `(~`) ) -> Cs = Cs1 ; Cs = Cs0 ),
    string_codes(W0, Cs),
    string_lower(W0, W),
    (   string_length(W, 1), Cs = [L], code_type(L, alpha)       % an initial
    ;   memberchk(W, ["e.g", "i.e", "cf", "vs", "al", "fig", "figs", "eq", "eqs", "sec", "tab",
                      "ref", "refs", "dr", "prof", "no", "approx", "resp", "p.es", "es", "cap",
                      "pag", "pp", "art", "st"])
    ),
    !.

%   The model must know what the author's own commands stand for

with_definitions(Text0, Text) :-
    session_variables(Variables),
    variables_behind(Variables, Text0, Used),
    variables_tex(Used, Definitions),
    string_concat(Definitions, Text0, Text).

outline(Doc, Id, I, Line) :-
    doc_node(Doc, I, node(_, Kind, T, _, _, _)),
    (   I == Id -> Mark = " <- the idea in question" ; Mark = "" ),
    format(string(Line), "- ~w: ~w~w", [Kind, T, Mark]).

%!  ai_ask(+Model, +Question, :Continue, -Answer)
%
%   Answer is proposal(Title, Text), or proposal(Title, Text, Note), with Text in
%   LaTeX, passage(New, Warning), article(Items, Note), where each of Items is
%   item(Kind, Title, Text), why(Text, By), see lc_model, or nothing(Message). The words arrive one
%   at a time: when Continue fails, the connection is closed, which also stops
%   the model.

ai_ask(Model, question(Command, About, Prompts, Schema), Continue, Answer) :-
    context(About, Model, Prompts, Context),
    maplist(chat(Model, Context, Schema, Continue), Prompts, Texts),
    (   About = article(Body)
    ->  Texts = [Text],
        article_part_answer(Command, Body, Text, Answer)
    ;   Schema == none
    ->  Texts = [Text],
        passage(About, Text, Answer)
    ;   catch(maplist(json_answer, Texts, Dicts), _, fail),
        (   Command == evidence
        ->  evidence(About, Dicts, Answer)
        ;   Command == citations
        ->  About = sources(ClaimPlain, Sources),
            check_citations(ClaimPlain, Sources, Dicts, Answer)
        ;   Command == matrix
        ->  Dicts = [Dict],
            About = matrix(TablePlain, Ideas, Sources, Undiscussed, Omitted),
            check_matrix(TablePlain, Ideas, Sources, Undiscussed, Omitted, Dict, Answer)
        ;   About = review(Ideas, Alone)
        ->  Dicts = [Dict],
            review(Command, Ideas, Alone, Dict, Answer)
        ;   Command == unblock
        ->  Dicts = [Dict],
            openings(About, Dict, Answer)
        ;   Dicts = [Dict],
            answer(Command, Dict, Answer)
        )
    ),
    !.
ai_ask(_, _, _, _) :-
    throw(ai(invalid)).

json_answer(Text, Dict) :-
    atom_json_dict(Text, Dict, []),
    is_dict(Dict).

%   A whole article, or an idea with many arrows, may need more room than the setting gives: then the model is
%   asked for as much as it takes, if it can. Two and a half letters for each
%   token is more than LaTeX in English takes; the rest is for the answer. If
%   it is still not enough, Ollama refuses the question: it does not cut it.

context(About, Model, [Prompt], Context) :-
    ( About = article(_) ; About = idea(_) ; About = review(_, _) ; About = matrix(_, _, _, _, _) ),
    !,
    config(ai, context, Usual),
    string_length(Prompt, L),
    Needed is L*2//5+2000,
    (   Needed =< Usual
    ->  Context = Usual
    ;   Context is (Needed+1023)//1024*1024,
        model_context(Model, Max),
        (   Context =< Max -> true ; throw(ai(article_too_long(Needed, Max))) )
    ).
context(_, _, _, Context) :-
    config(ai, context, Context).

model_context(Model, Max) :-
    atom_json_dict(Body, _{model:Model}, [as(string)]),
    address('/api/show', URL),
    setup_call_cleanup(
        http_open(URL, In, [ post(string('application/json', Body)),
                             status_code(Code), timeout(10) ]),
        ( check_status(Code, In), json_read_dict(In, Reply) ),
        close(In)),
    (   get_dict(model_info, Reply, Info),
        get_dict(Key, Info, Max),
        atom_concat(_, '.context_length', Key)
    ->  true
    ;   Max = inf                           % unknown: Ollama will tell
    ).

chat(Model, Context, Schema, Continue, Prompt, Text) :-
    config(ai, role, Role),
    config(ai, timeout, Timeout),
    config(ai, thinking, Thinking),
    Request0 = _{ model:Model, stream:true,
                  truncate:false, shift:false,      % an error, not a silent cut
                  options:_{num_ctx:Context, temperature:0.3},
                  messages:[ _{role:system, content:Role},
                             _{role:user, content:Prompt} ] },
    (   Thinking == no -> put_dict(think, Request0, false, Request1) ; Request1 = Request0 ),
    (   Schema == none -> Request = Request1 ; put_dict(format, Request1, Schema, Request) ),
    atom_json_dict(Body, Request, [as(string)]),
    address('/api/chat', URL),
    setup_call_cleanup(
        http_open(URL, In, [ post(string('application/json', Body)),
                             status_code(Code), timeout(Timeout) ]),
        ( check_status(Code, In),
          set_stream(In, encoding(utf8)),
          words(In, Continue, Words) ),
        close(In, [force(true)])),
    atomic_list_concat(Words, Text0),
    atom_string(Text0, Text).

words(In, Continue, Words) :-
    (   call(Continue) -> true ; throw(ai(stopped)) ),
    read_line_to_string(In, Line),
    (   Line == end_of_file
    ->  throw(ai(interrupted))
    ;   atom_json_dict(Line, Dict, []),
        (   get_dict(error, Dict, Msg)
        ->  throw(ai(refused(200, Msg)))
        ;   get_dict(message, Dict, Message),
            get_dict(content, Message, Word),
            Words = [Word|Words1],
            (   get_dict(done, Dict, true)
            ->  (   get_dict(done_reason, Dict, "length")
                ->  throw(ai(too_long))
                ;   Words1 = []
                )
            ;   words(In, Continue, Words1)
            )
        )
    ).

answer(why, Dict, why(Text, By)) :-
    get_dict(reason, Dict, Reason0),
    get_dict(verdict, Dict, Verdict),
    normalize(Reason0, Reason),
    Reason \== "",
    (   Verdict == "clear"
    ->  Text = Reason, By = ai
    ;   memberchk(Verdict-Start, ["none"-"No clear reason", "reverse"-"The reverse seems right"]),
        format(string(Text), "~w: ~w", [Start, Reason]),
        By = doubt
    ).
answer(points, Dict, proposal("Points to discuss", Text)) :-
    get_dict(points, Dict, Points),
    item_list(Points, Text).
answer(critique, Dict, Answer) :-
    get_dict(counterarguments, Dict, Against),
    get_dict(weaknesses, Dict, Weak),
    findall(Part, ( member(Heading-Items, ["Counterarguments:"-Against,
                                           "Logical weaknesses:"-Weak]),
                    item_list(Items, List),
                    format(string(Part), "~w~n~w", [Heading, List]) ), Parts),
    (   Parts == []
    ->  Answer = nothing("AI: the model finds nothing to object")
    ;   atomic_list_concat(Parts, '\n\n', A),
        atom_string(A, Text),
        Answer = proposal("Counterarguments and weaknesses", Text)
    ).

%   Questions, and openings of sentences to complete. All of them are comments of
%   LaTeX, so that none can end up in the article by oversight. An opening with
%   nothing to fill in is a finished sentence, and one with a number that the
%   model has not been told is made up: neither is kept.

openings(idea(Told), Dict, passage(Text, "")) :-
    get_dict(questions, Dict, Questions0),
    get_dict(openings, Dict, Openings0),
    maplist(normalize, Questions0, Questions1),
    exclude(==(""), Questions1, Questions),
    Questions = [_|_],
    numbers(Told, Known),
    findall(O, ( member(O0, Openings0), normalize(O0, O1), opening(O1, Known, O) ), Openings),
    findall(L, ( member(Q, Questions), string_concat("% ? ", Q, L) ), Ls1),
    findall(L, ( member(O, Openings), string_concat("% > ", O, L) ), Ls2),
    append(Ls1, Ls2, Ls),
    atomic_list_concat(Ls, '\n', A),
    atom_string(A, Text).

opening(S0, Known, S) :-
    atomic_list_concat(Parts, '…', S0),
    atomic_list_concat(Parts, '...', S2),
    (   once(sub_string(S2, _, _, _, "["))      % [...], or a hint such as [the method]
    ->  S1 = S2
    ;   atomic_list_concat([P|Ps], '...', S2), Ps = [_|_],
        atomic_list_concat([P|Ps], '[...]', S1)
    ),
    numbers(S1, Ns),
    subtract(Ns, Known, []),
    cell_tex(S1, S).

%   The model writes the fields in the order of the schema, and does better if it
%   thinks of them in that one: a dict would not keep it, json/1 does.
%
%   A finding is about an idea, and quotes it. One whose quotation is nowhere in
%   the article is refused; one that has the number of another idea is moved
%   there. The model must also look for what is missing in the other ideas, and say
%   where it found it: then there is no gap, unless that is too late for the
%   reader. Whether a finding is right, only the author can say.

review(gaps, Ideas, _, Dict, Answer) :-
    get_dict(findings, Dict, Found),
    findall(N-Line, ( member(F, Found), finding(Ideas, F, N, Line), \+ found(Ideas, F, N) ), Pairs0),
    aggregate_all(count, ( member(F, Found), finding(Ideas, F, N, _), found(Ideas, F, N) ), Answered),
    sort(1, @=<, Pairs0, Pairs1),
    list_to_set(Pairs1, Pairs2),
    findall(0-S, ( step(Step, S), get_dict(Step, Dict, N), \+ memberchk(idea(N, _, _, _, _), Ideas) ), Steps),
    findall(M-S, unexplained(Ideas, Dict, M, S), Shorts),
    findall(M-S, unanswered(Ideas, Dict, M, S), Promises0),
    list_to_set(Promises0, Promises),
    exclude(repeats(Ideas, Dict), Pairs2, Pairs3),
    append([Steps, Promises, Shorts, Pairs3], Pairs),
    length(Found, All), length(Pairs0, Kept),
    Refused is All-Kept-Answered,
    ( Refused =:= 0 -> Note = "" ; format(string(Note), "refused because the quotation is not in the article: ~d", [Refused]) ),
    (   Pairs == []
    ->  ( Note == "" -> More = "" ; string_concat(", ", Note, More) ),
        format(string(Msg), "AI: no gap found~w. This does not mean that there is none", [More]),
        Answer = nothing(Msg)
    ;   pairs_values(Pairs, Lines),
        itemize(Lines, Text),
        Answer = review("Gaps and logical jumps", Text, Note)
    ).

%   The model tells which ideas could go. Which ones should be linked better is not
%   for it to say, since it names two for any article: the arrows tell that.

review(message, Ideas, Alone, Dict, review("Central message", Text, Note)) :-
    get_dict(message, Dict, Message0), normalize(Message0, Message), Message \== "",
    get_dict(respect, Dict, Respect0), normalize(Respect0, Respect),
    get_dict(out_of_focus, Dict, Out),
    cell_tex(Message, M), cell_tex(Respect, R),
    stated(Ideas, Dict, Stated, Note),
    findall(L, ( member(O, Out), get_dict(advice, O, "cut"),
                 get_dict(idea, O, N), named(Ideas, N, Idea),
                 get_dict(reason, O, Why0), normalize(Why0, Why), cell_tex(Why, W),
                 format(string(L), "Out of focus, perhaps to cut: ~w. ~w", [Idea, W]) ), Ls1),
    findall(L, ( member(N, Alone), named(Ideas, N, Idea),
                 format(string(L), "No arrow links it to the others: ~w", [Idea]) ), Ls2),
    append(Ls1, Ls2, Ls),
    format(string(L1), "What a reader understands: ~w", [M]),
    format(string(L2), "In which respect: ~w", [R]),
    append([L1, L2, Stated], Ls, Lines),
    itemize(Lines, Text).

%   The Introduction is the first section. That the message is there is believed
%   only with a sentence that is really there.

stated(Ideas, Dict, Line, Note) :-
    get_dict(stated, Dict, Stated), get_dict(idea, Dict, N0), get_dict(quote, Dict, Quote0),
    introduction(Ideas, Intro),
    (   Stated == "no"
    ->  Line = "In the Introduction: not stated, for the model.", Note = ""
    ;   sentence(Quote0), quoted(Intro, N0, Quote0, N, Quote)
    ->  named(Ideas, N, Idea),
        nearest(Stated, How),
        format(string(Line), "In the Introduction: ~w ~w, ``~w''", [How, Idea, Quote]),
        Note = ""
    ;   sentence(Quote0), quoted(Ideas, N0, Quote0, N, _)       % asked for the introduction, it looked elsewhere
    ->  named(Ideas, N, Idea),
        format(string(Line), "In the Introduction: not found. The sentence that the model gives comes later, in ~w", [Idea]),
        Note = ""
    ;   Line = "In the Introduction: the model says that it is there, but what it quotes is not. Look for it.",
        Note = "the sentence quoted is not in the Introduction"
    ).

sentence(Quote) :-                          % not a word or two
    letters(Quote, Letters), string_length(Letters, L), L >= 15.

%   The nearest sentence of the introduction can be on the same subject and yet
%   say nothing of the claim: asked for "in part", the model said so of both cases

nearest("claim",    "stated in").
nearest("question", "only as a question or an aim, in").
nearest("subject",  "not stated. The nearest sentence only names the subject, in").

%   A question of the introduction, that is of the first section, to which the
%   model finds no answer

unanswered(Ideas, Dict, N, Line) :-
    get_dict(promises, Dict, Ps),
    member(P, Ps),
    get_dict(idea, P, N0), get_dict(quote, P, Quote0), get_dict(answered_in, P, M),
    introduction(Ideas, Intro),
    quoted(Intro, N0, Quote0, N, Quote),
    \+ ( memberchk(idea(M, _, _, _, _), Ideas), M =\= N ),
    named(Ideas, N, Idea),
    format(string(Line), "~w, ``~w'': no idea answers", [Idea, Quote]).

%   A finding of kind echo about the same idea is most likely the same question

repeats(Ideas, Dict, N-Line) :-
    gap_kind("echo", Name),
    once(sub_string(Line, _, _, _, Name)),
    unanswered(Ideas, Dict, N, _),
    !.

introduction(Ideas, Intro) :-
    (   append(_, [First|Rest], Ideas), First = idea(_, _, section, _, _)
    ->  (   append(Before, [idea(_, _, section, _, _)|_], Rest) -> true ; Before = Rest ),
        Intro = [First|Before]
    ;   Intro = Ideas
    ).

%   An abbreviation at its first use, if its words in full are not there or
%   before. The model copies them: asked for the idea that has them, it gave the
%   one that only uses the abbreviation.

unexplained(Ideas, Dict, N, Line) :-
    get_dict(abbreviations, Dict, Shorts),
    member(A, Shorts),
    get_dict(common, A, false),
    get_dict(name, A, Name), get_dict(words, A, Words),
    Name \== "",
    once(( member(idea(N, _, _, _, Text), Ideas), sub_string(Text, _, _, _, Name) )),
    \+ explained(Ideas, N, Name, Words),
    named(Ideas, N, Idea),
    cell_tex(Name, Tex),
    format(string(Line), "~w, ``~w'': an abbreviation used before it is explained", [Idea, Tex]).

explained(Ideas, N, Name, Words0) :-
    letters(Words0, Words), letters(Name, Short),
    string_length(Words, L), string_length(Short, L0), L > L0,
    \+ string_concat(Short, _, Words),       % "DNR, taken from the register"
    member(idea(M, _, _, Title, Text), Ideas), M =< N,
    member(S, [Title, Text]), letters(S, Letters),
    sub_string(Letters, _, _, _, Words),
    !.

finding(Ideas, F, N, Line) :-
    get_dict(idea, F, N0), get_dict(quote, F, Quote0), get_dict(kind, F, Kind), get_dict(missing, F, Why0),
    gap_kind(Kind, Name),
    normalize(Why0, Why),
    Why \== "",
    quoted(Ideas, N0, Quote0, N, Quote),
    named(Ideas, N, Idea),
    cell_tex(Why, WhyTex),
    format(string(Line), "~w, ``~w''. ~w: ~w", [Idea, Quote, Name, WhyTex]).

found(Ideas, F, N) :-
    get_dict(found_in, F, M),
    memberchk(idea(M, _, _, _, _), Ideas),
    ( get_dict(kind, F, "prerequisite") -> M < N ; M =\= N ).

%   The number of the idea that has these words, better if N0

quoted(Ideas, N0, Quote0, N, QuoteTex) :-
    normalize(Quote0, Quote1),
    split_string(Quote1, "", "\"'`. ", [Quote]),
    letters(Quote, Wanted),
    string_length(Wanted, L), L >= 2,
    ( N = N0 ; true ),
    member(idea(N, _, _, Title, Text), Ideas),
    ( S = Text ; S = Title ),
    letters(S, Letters),
    once(sub_string(Letters, _, _, _, Wanted)),
    !,
    quote_tex(Quote, QuoteTex).

%   A quotation may be LaTeX: it is copied as it is only if that is harmless

quote_tex(Quote, Tex) :-
    (   once(( member(C, ["\\", "$", "{"]), sub_string(Quote, _, _, _, C) ))
    ->  format(string(Tex), "\\verb|~w|", [Quote]),
        \+ sub_string(Quote, _, _, _, "|")
    ;   cell_tex(Quote, Tex)
    ).

named(Ideas, N, S) :-
    memberchk(idea(N, _, _, Title, _), Ideas),
    cell_tex(Title, T),
    format(string(S), "~d \\emph{~w}", [N, T]).

itemize(Lines0, Text) :-
    findall(L, ( member(L0, Lines0), string_concat("  \\item ", L0, L) ), Ls),
    append(["\\begin{itemize}"|Ls], ["\\end{itemize}"], Lines),
    atomic_list_concat(Lines, '\n', A),
    atom_string(A, Text).

%   Only what can be checked is kept: the key is one of those asked about, and
%   the quotation is in its abstract. Whether it really supports the idea, only a
%   reader can say.

evidence(abstracts(Pairs), Dicts, Answer) :-
    aggregate_all(count, ( member(_-A, Pairs), A \== "" ), Read),
    aggregate_all(count, member(_-"", Pairs), Without),
    findall(Item, ( member(D, Dicts), get_dict(evidence, D, Items), member(Item, Items) ), All),
    findall(Key-Line, ( member(Item, All), checked(Pairs, Item, Key, Line) ), Found0),
    list_to_set(Found0, Found),
    length(All, NAll), length(Found0, N0), length(Found, N),
    Refused is NAll-N0,
    format(string(Read1), "Abstracts read: ~d; entries skipped for lack of one: ~d", [Read, Without]),
    (   Refused =:= 0
    ->  Note = Read1
    ;   format(string(Note), "~w; refused because the quotation is not in the abstract: ~d",
               [Read1, Refused])
    ),
    (   N =:= 0
    ->  format(string(Msg), "AI: no supporting evidence found. ~w", [Note]),
        Answer = nothing(Msg)
    ;   pairs_values(Found, Lines0),
        append(["\\begin{itemize}"|Lines0], ["\\end{itemize}"], Lines),
        atomic_list_concat(Lines, '\n', A1),
        atom_string(A1, Text),
        Answer = proposal("Supporting evidence", Text, Note)
    ).

checked(Pairs, Item, Key, Line) :-
    get_dict(key, Item, Key0), get_dict(quote, Item, Quote0), get_dict(reason, Item, Reason0),
    normalize(Quote0, Quote1), normalize(Reason0, Reason),
    split_string(Key0, "", "[] ", [Key]),
    memberchk(ref(Key, _, _, _, _)-Abstract, Pairs),
    split_string(Quote1, "", "\"'` .", [Quote]),
    letters(Quote, Wanted), letters(Abstract, Letters),
    string_length(Wanted, L), L >= 10,
    once(sub_string(Letters, _, _, _, Wanted)),
    cell_tex(Quote, QuoteTex), cell_tex(Reason, ReasonTex),
    format(string(Line), "  \\item \\cite{~w}: ``~w''. ~w", [Key, QuoteTex, ReasonTex]).

%   Checks each claim made with \cite{key} against the local PDF or the abstract

check_citations(ClaimPlain, Sources, Dicts, Answer) :-
    aggregate_all(count, member(source(_, pdf, _, _), Sources), NPdf),
    aggregate_all(count, member(source(_, abstract, _, _), Sources), NAbs),
    findall(K, member(source(ref(K, _, _, _, _), none, _, _), Sources), Unchecked),
    length(Unchecked, NNone),
    findall(Item, ( member(D, Dicts), get_dict(citations, D, Items), member(Item, Items) ), All),
    findall(Rank-(Key-Line),
            ( member(Item, All),
              checked_citation(ClaimPlain, Sources, Item, Rank, Key, Line) ),
            Verified0),
    keysort(Verified0, Verified1),
    pairs_values(Verified1, KeyLines0),
    list_to_set(KeyLines0, KeyLines),
    pairs_values(KeyLines, VerifiedLines),
    findall(ULine,
            ( member(UK, Unchecked),
              format(string(ULine), "\\cite{~w}: not checked (no local PDF or abstract in the .bib)", [UK]) ),
            UncheckedLines),
    append(VerifiedLines, UncheckedLines, AllLines),
    length(All, NAll), length(Verified0, NKept),
    Refused is NAll-NKept,
    format(string(Counts), "PDFs read: ~d; abstracts read: ~d; without text: ~d", [NPdf, NAbs, NNone]),
    ( Refused =:= 0
    -> Note = Counts
    ; format(string(Note), "~w; refused because a quotation was not found: ~d", [Counts, Refused])
    ),
    ( AllLines == []
    -> format(string(Msg), "AI: no citation checked. ~w", [Note]),
        Answer = nothing(Msg)
    ; itemize(AllLines, Text),
        Answer = proposal("Citation check", Text, Note)
    ).

checked_citation(ClaimPlain, Sources, Item, Rank, Key, Line) :-
    get_dict(key, Item, Key0),
    get_dict(claim, Item, Claim0),
    get_dict(verdict, Item, Verdict),
    get_dict(quote, Item, Quote0),
    get_dict(reason, Item, Reason0),
    normalize(Claim0, Claim1),
    normalize(Quote0, Quote1),
    normalize(Reason0, Reason),
    Reason \== "",
    split_string(Key0, "", "[] ", [Key]),
    memberchk(source(ref(Key, _, _, _, _), Kind, _, SourceFull), Sources),
    Kind \== none,
    split_string(Claim1, "", "\"'`. ", [Claim]),
    letters(Claim, ClaimWanted),
    string_length(ClaimWanted, CL), CL >= 4,
    letters(ClaimPlain, IdeaLetters),
    once(sub_string(IdeaLetters, _, _, _, ClaimWanted)),
    quote_tex(Claim, ClaimTex),
    cell_tex(Reason, ReasonTex),
    ( Kind == pdf -> Origin = "PDF" ; Origin = "abstract" ),
    verdict_head(Verdict, Rank, Head),
    ( Verdict == "unsure", split_string(Quote1, "", "\"'`. ", [""])
    -> format(string(Line), "~w \\cite{~w} (~w), on ``~w''. ~w",
              [Head, Key, Origin, ClaimTex, ReasonTex])
    ; split_string(Quote1, "", "\"'`. ", [Quote]),
        letters(Quote, QuoteWanted),
        string_length(QuoteWanted, QL), QL >= 10,
        letters(SourceFull, SourceLetters),
        once(sub_string(SourceLetters, _, _, _, QuoteWanted)),
        cell_tex(Quote, QuoteTex),
        format(string(Line), "~w \\cite{~w} (~w), on ``~w'': ``~w''. ~w",
               [Head, Key, Origin, ClaimTex, QuoteTex, ReasonTex])
    ).

verdict_head("contradicted", 1, "\\textbf{Contradicted}").
verdict_head("unsure", 2, "\\textbf{Not confirmed}").
verdict_head("supported", 3, "Supported").

%   Checks a comparison table against the ideas of the article and cited sources

check_matrix(TablePlain, Ideas, Sources, Undiscussed, Omitted, Dict, Answer) :-
    get_dict(mismatches, Dict, RawList),
    findall(Line,
            ( member(M, RawList),
              checked_mismatch(TablePlain, Ideas, Sources, M, Line) ),
            Found0),
    list_to_set(Found0, Found),
    length(RawList, NAll), length(Found0, NKept),
    Refused is NAll-NKept,
    table_gap_lines(Undiscussed, "Cited in this table, not discussed in any text of the article", Gap1),
    table_gap_lines(Omitted, "Cited in the linked texts, not included in this table", Gap2),
    append([Found, Gap1, Gap2], AllLines),
    ( Refused =:= 0
    -> Note = ""
    ; format(string(Note), "refused because a quotation was not found: ~d", [Refused])
    ),
    ( AllLines == []
    -> ( Note == "" -> More = "" ; string_concat(", ", Note, More) ),
        format(string(Msg), "AI: no discrepancy found between this table and the texts~w. This does not mean that there is none", [More]),
        Answer = nothing(Msg)
    ; itemize(AllLines, Text),
        Answer = proposal("Table check", Text, Note)
    ).

checked_mismatch(TablePlain, Ideas, Sources, M, Line) :-
    get_dict(cell, M, Cell0),
    get_dict(where, M, Where),
    get_dict(quote, M, Quote0),
    get_dict(reason, M, Reason0),
    normalize(Cell0, Cell1),
    normalize(Reason0, Reason),
    Reason \== "",
    split_string(Cell1, "", "\"'`. ", [Cell]),
    letters(Cell, CellWanted),
    string_length(CellWanted, CL), CL >= 2,
    letters(TablePlain, TableLetters),
    once(sub_string(TableLetters, _, _, _, CellWanted)),
    quote_tex(Cell, CellTex),
    cell_tex(Reason, ReasonTex),
    ( Where == "idea"
    -> get_dict(idea, M, N0),
        quoted(Ideas, N0, Quote0, N, QuoteTex),
        named(Ideas, N, IdeaName),
        format(string(Line), "Cell ``~w'' vs.~~idea ~w, ``~w'': ~w",
               [CellTex, IdeaName, QuoteTex, ReasonTex])
    ; Where == "reference",
        get_dict(key, M, Key0),
        split_string(Key0, "", "[] ", [Key]),
        memberchk(source(ref(Key, _, _, _, _), Kind, _, SourceFull), Sources),
        Kind \== none,
        normalize(Quote0, Quote1),
        split_string(Quote1, "", "\"'`. ", [Quote]),
        letters(Quote, QW),
        string_length(QW, QL), QL >= 10,
        letters(SourceFull, SourceLetters),
        once(sub_string(SourceLetters, _, _, _, QW)),
        cell_tex(Quote, QuoteTex),
        ( Kind == pdf -> Origin = "PDF" ; Origin = "abstract" ),
        format(string(Line), "Cell ``~w'' vs.~~\\cite{~w} (~w), ``~w'': ~w",
               [CellTex, Key, Origin, QuoteTex, ReasonTex])
    ).

table_gap_lines([], _, []) :- !.
table_gap_lines(Keys, Prefix, [Line]) :-
    findall(C, ( member(K, Keys), format(string(C), "\\cite{~w}", [K]) ), Cs),
    atomic_list_concat(Cs, ', ', List),
    format(string(Line), "~w: ~w", [Prefix, List]).

%   Two texts are the same if their letters and digits are

letters(S0, S) :-
    string_lower(S0, S1),
    string_codes(S1, Cs1),
    phrase(uncited(Cs0), Cs1),
    include(letter, Cs0, Cs),
    string_codes(S, Cs).

letter(C) :- code_type(C, alnum).

%   Without \cite{...} and \ref{...}: who copies a sentence often leaves them out

uncited(Cs) -->
    "\\", string_without(`[{ \\`, Name), ( "[", string_without(`]`, _), "]" ; "" ),
    "{", string_without(`}`, _), "}",
    { atom_codes(Command, Name), member(S, [cite, ref]), sub_atom(Command, _, _, _, S) },
    !, uncited(Cs).
uncited([C|Cs]) --> [C], !, uncited(Cs).
uncited([]) --> [].

%   The abstract, or the conclusions with their heading, which the model writes
%   in the language of the article

article_part_answer(Command, Body, Text0, article(Items, Note)) :-
    trim(Text0, Text1),
    without_marks(Text1, Text2),
    foldl(without_command, ["\\begin{abstract}", "\\end{abstract}"], Text2, Text3),
    trim(Text3, Text4),
    (   first_heading(Text4, Heading, Text5),
        ( Command == abstract -> abstract_heading(Text4, Heading) ; true )
    ->  true
    ;   Heading = "Conclusions", Text5 = Text4
    ),
    escape_percent(Text5, Text),
    Text \== "",
    (   Command == abstract
    ->  Items = [item(abstract, "Abstract", Text)]
    ;   Items = [item(section, Heading, ""), item(text, Heading, Text)]
    ),
    not_in_article(Text, Body, New),
    (   New == []
    ->  Note = ""
    ;   atomic_list_concat(New, ', ', L),
        format(string(Note), "Not in the article: ~w", [L])
    ).

without_command(Command, S0, S) :-
    atomic_list_concat(Parts, Command, S0),
    atomic_list_concat(Parts, A),
    atom_string(A, S).

%   A short first line without a full stop, maybe as a \section or in Markdown

first_heading(Text0, Heading, Text) :-
    once(sub_string(Text0, B, 1, A, "\n")),
    sub_string(Text0, 0, B, _, Line0),
    foldl(without_command, ["\\section*{", "\\section{"], Line0, Line),
    split_string(Line, "", "#*{}: \t\r", [Heading]),
    string_length(Heading, L), L > 0, L =< 60,
    \+ sub_string(Heading, _, 1, 0, "."),
    sub_string(Text0, _, A, 0, Text1),
    trim(Text1, Text).

%   The abstract was asked for without a heading: a short first line may be
%   just its first words

abstract_heading(Text, _) :-
    member(Mark, ["#", "\\section"]),
    string_concat(Mark, _, Text),
    !.
abstract_heading(_, Heading) :-
    string_lower(Heading, Name),
    memberchk(Name, ["abstract", "summary", "sommario", "riassunto", "résumé",
                     "zusammenfassung", "resumen", "resumo"]).

%   In LaTeX, what follows a bare % would vanish

escape_percent(S0, S) :-
    string_codes(S0, Cs0),
    escaped(Cs0, Cs),
    string_codes(S, Cs).

escaped([], []).
escaped([0'\\, C|Cs0], [0'\\, C|Cs]) :- !, escaped(Cs0, Cs).
escaped([0'%|Cs0], [0'\\, 0'%|Cs]) :- !, escaped(Cs0, Cs).
escaped([C|Cs0], [C|Cs]) :- escaped(Cs0, Cs).

%   Numbers, citations and references of the answer that the article does not
%   have. Numbers in words are not seen.

not_in_article(Text, Body, New) :-
    numbers(Text, Ns), numbers(Body, Known),
    findall(N, ( member(N, Ns), \+ memberchk(N, Known) ), New1),
    keys(Text, Ks), keys(Body, KnownKeys),
    findall(K, ( member(K, Ks), \+ memberchk(K, KnownKeys) ), New2),
    append(New1, New2, New3),
    list_to_set(New3, New).

keys(Text, Keys) :-
    command_arguments(Text, fixed_command, Pairs),
    findall(K, ( member(_-Arg, Pairs), split_string(Arg, ",", " \t\n", Ks), member(K, Ks) ), Keys).

numbers(Text, Ns) :-
    string_codes(Text, Cs),
    phrase(numbers(Ns), Cs).

numbers([N|Ns]) -->
    digits([C|Cs]),
    decimals(Ds),
    !,
    { append([C|Cs], Ds, All), string_codes(N, All) },
    numbers(Ns).
numbers(Ns) --> [_], !, numbers(Ns).
numbers([]) --> [].

decimals([P|Ds]) -->
    [P], { memberchk(P, `.,`) },
    digits([D|Ds1]),
    decimals(Ds2),
    !,
    { append([D|Ds1], Ds2, Ds) }.
decimals([]) --> [].

%   A new passage. Fails if it is empty. Models often put marks around it.

passage(passage(Old), Text0, Answer) :-
    trim(Text0, Text1),
    without_marks(Text1, Text2),
    Text2 \== "",
    trim(Old, Middle),
    (   Text2 == Middle
    ->  Answer = nothing("AI: the model would leave the text as it is")
    ;   once(sub_string(Old, B, _, A, Middle)),
        sub_string(Old, 0, B, _, Before),           % the blanks at the ends
        sub_string(Old, _, A, 0, After),
        atomic_list_concat([Before, Text2, After], New0),
        atom_string(New0, New),
        changes(Old, New, Warning),
        Answer = passage(New, Warning)
    ).

trim(S0, S) :-
    split_string(S0, "", " \t\r\n", [S]).

without_marks(S0, S) :-
    member(Open-Close, ["```"-"```", "<<<"-">>>"]),
    string_concat(Open, S1, S0),
    string_concat(S2, Close, S1),
    !,
    (   Open == "```", once(sub_string(S2, B, _, A, "\n")), B < 10     % ```latex
    ->  sub_string(S2, _, A, 0, S3)
    ;   S3 = S2
    ),
    trim(S3, S).
without_marks(S, S).

%   What must not change, and did. Warning is "" if nothing did. That the
%   meaning is still the same, only a reader can say.

changes(Old, New, Warning) :-
    fixed_parts(Old, Before),
    fixed_parts(New, After),
    left_over(Before, After, Lost),
    left_over(After, Before, Added),
    findall(S, ( member(Text-Parts, ["lost"-Lost, "added"-Added]), Parts \== [],
                 atomic_list_concat(Parts, ', ', L),
                 format(string(S), "~w ~w", [Text, L]) ), Ss),
    atomic_list_concat(Ss, '; ', W),
    atom_string(W, Warning).

%   Citations, references, labels and formulas

fixed_parts(Text, Parts) :-
    command_arguments(Text, fixed_command, Pairs),
    syntax_parts(Text, text, Coloured),
    findall(P, (   member(Name-Arg, Pairs),
                   format(string(P), "\\~w{~w}", [Name, Arg])
               ;   member(part(formula, B, L), Coloured),
                   sub_string(Text, B, L, _, F),
                   split_string(F, " \t\n", " \t\n", Fs),
                   atomic_list_concat(Fs, A), atom_string(A, P),
                   \+ memberchk(P, ["", "$", "$$"])
               ), Parts).

fixed_command("label") :- !.
fixed_command(Name) :-
    member(S, ["cite", "ref"]),
    sub_string(Name, _, _, _, S),
    !.

left_over(Parts, Others, Left) :-
    foldl(remove_one, Others, Parts, Left).

remove_one(P, Ps0, Ps) :-
    (   selectchk(P, Ps0, Ps1) -> Ps = Ps1 ; Ps = Ps0 ).

%   The model is asked for plain text: here it becomes a LaTeX list. Fails if
%   there are no items.

item_list(Items0, Text) :-
    maplist(normalize, Items0, Items1),
    exclude(==(""), Items1, Items),
    Items = [_|_],
    maplist(cell_tex, Items, Lines),
    itemize(Lines, Text).

normalize(S0, S) :-
    string(S0),
    string_codes(S0, Cs0),
    phrase(commands(Cs1), Cs0),
    string_codes(S1, Cs1),
    normalize_space(string(S), S1).

%   Models write \text in JSON without doubling the backslash: there it means a
%   tab and "ext". No model means a tab or a form feed. A new line may be meant,
%   unless what follows can only be the rest of \neq and the like.

commands([0'\\, 0'n|Cs]) -->
    [0'\n], rest_of_command(Rest),
    !,
    commands(Cs1),
    { append(Rest, Cs1, Cs) }.
commands(Cs) -->
    [C],
    !,
    {   nth0(I, `\t\f\b\r`, C), nth0(I, `tfbr`, L) -> Cs = [0'\\, L|Cs1] ; Cs = [C|Cs1] },
    commands(Cs1).
commands([]) --> [].

rest_of_command(Rest) -->
    { member(Rest, [`eq`, `eg`, `abla`, `ot`]) },
    Rest.

%!  ai_error(+Error, -Message) is semidet.
%   Fails for an error that is not about Ollama

ai_error(ai(stopped), "AI: stopped") :- !.
ai_error(ai(invalid), "AI: the answer does not have the form asked for. Try again, or another model") :- !.
ai_error(ai(interrupted), "AI: Ollama closed the connection before the end of the answer") :- !.
ai_error(ai(too_long), "AI: no room left for the answer. Raise \"context\" in logicalcompose.ini") :- !.
ai_error(ai(article_too_long(Needed, Max)), S) :-
    !,
    format(string(S), "AI: the article needs about ~d tokens, and this model can hold ~w. \c
                       Nothing was sent: choose another model", [Needed, Max]).
ai_error(ai(refused(_, Msg)), S) :-
    !,
    format(string(S), "AI: Ollama says: ~w", [Msg]).
ai_error(error(timeout_error(_, _), _), "AI: no answer in time. See \"timeout\" in logicalcompose.ini") :- !.
ai_error(error(socket_error(_, _), _), S) :-
    !,
    config(ai, address, Address),
    format(string(S), "AI: no Ollama at ~w. Is it running?", [Address]).

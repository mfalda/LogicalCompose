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
          [ ai_models/1,            % -Models
            ai_command/3,           % ?Command, ?MenuText, ?ArrowLabel
            ai_question/5,          % +Command, +Doc, +ArticleTitle, +Id, -Question
            ai_ask/4,               % +Model, +Question, :Continue, -Answer
            ai_error/2              % +Error, -Message; fails if unknown
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(readutil)).
:- use_module(library(http/http_open)).
:- use_module(library(json)).
:- use_module(lc_model).
:- use_module(lc_config).
:- use_module(lc_insert).

:- meta_predicate ai_ask(+, +, 0, -).

%   ai_command(Command, MenuText, ArrowLabel)
%   The prompt of each command is in the [ai] section of the .ini.

ai_command(points,   "AI: suggest points to discuss",                "suggests").
ai_command(critique, "AI: counterarguments and logical weaknesses",  "attacked by").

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

%!  ai_question(+Command, +Doc, +ArticleTitle, +Id, -Question)
%   Question is question(Command, Prompt, Schema).

ai_question(Command, Doc, Title, Id, question(Command, Prompt, Schema)) :-
    config(ai, Command, Task),
    schema(Command, Schema),
    article_part(Doc, Title, Id, Part),
    format(string(Prompt), "~w~n~n~w", [Part, Task]).

schema(points, Schema)   :- list_schema([points], 2, Schema).
schema(critique, Schema) :- list_schema([counterarguments, weaknesses], 0, Schema).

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
    (   Text0 == '' -> Text = '(no text yet)' ; Text = Text0 ),
    format(string(Part),
           "Title of the article: ~w~n~nIts parts, in order:~n~w~n~n\c
            The idea in question is \"~w\". Its text, in LaTeX:~n<<<~n~w~n>>>",
           [Title, Outline, Name, Text]).

outline(Doc, Id, I, Line) :-
    doc_node(Doc, I, node(_, Kind, T, _, _, _)),
    (   I == Id -> Mark = " <- the idea in question" ; Mark = "" ),
    format(string(Line), "- ~w: ~w~w", [Kind, T, Mark]).

%!  ai_ask(+Model, +Question, :Continue, -Answer)
%
%   Answer is proposal(Title, Text), with Text in LaTeX, or nothing(Message).
%   The words arrive one
%   at a time: when Continue fails, the connection is closed, which also stops
%   the model.

ai_ask(Model, question(Command, Prompt, Schema), Continue, Answer) :-
    config(ai, role, Role),
    config(ai, context, Context),
    config(ai, timeout, Timeout),
    config(ai, thinking, Thinking),
    Request0 = _{ model:Model, stream:true, format:Schema,
                  truncate:false, shift:false,      % an error, not a silent cut
                  options:_{num_ctx:Context, temperature:0.3},
                  messages:[ _{role:system, content:Role},
                             _{role:user, content:Prompt} ] },
    (   Thinking == no -> Request = Request0.put(think, false) ; Request = Request0 ),
    atom_json_dict(Body, Request, [as(string)]),
    address('/api/chat', URL),
    setup_call_cleanup(
        http_open(URL, In, [ post(string('application/json', Body)),
                             status_code(Code), timeout(Timeout) ]),
        ( check_status(Code, In),
          set_stream(In, encoding(utf8)),
          words(In, Continue, Words) ),
        close(In, [force(true)])),
    atomic_list_concat(Words, Text),
    (   catch(atom_json_dict(Text, Dict, []), _, fail),
        is_dict(Dict),
        answer(Command, Dict, Answer)
    ->  true
    ;   throw(ai(invalid))
    ).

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

%   The model is asked for plain text: here it becomes a LaTeX list. Fails if
%   there are no items.

item_list(Items0, Text) :-
    maplist(normalize, Items0, Items1),
    exclude(==(""), Items1, Items),
    Items = [_|_],
    findall(L, ( member(I, Items), cell_tex(I, T),
                 string_concat("  \\item ", T, L) ), Ls),
    append(["\\begin{itemize}"|Ls], ["\\end{itemize}"], Lines),
    atomic_list_concat(Lines, '\n', A),
    atom_string(A, Text).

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
ai_error(ai(refused(_, Msg)), S) :-
    !,
    format(string(S), "AI: Ollama says: ~w", [Msg]).
ai_error(error(timeout_error(_, _), _), "AI: no answer in time. See \"timeout\" in logicalcompose.ini") :- !.
ai_error(error(socket_error(_, _), _), S) :-
    !,
    config(ai, address, Address),
    format(string(S), "AI: no Ollama at ~w. Is it running?", [Address]).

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
            ai_question/6,          % +Command, +Doc, +ArticleTitle, +Id, +About, -Question
            ai_ask/4,               % +Model, +Question, :Continue, -Answer
            ai_error/2              % +Error, -Message; fails if unknown
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(readutil)).
:- use_module(library(pairs)).
:- use_module(library(aggregate)).
:- use_module(library(http/http_open)).
:- use_module(library(json)).
:- use_module(lc_model).
:- use_module(lc_config).
:- use_module(lc_insert).
:- use_module(lc_bib).
:- use_module(lc_syntax).

:- meta_predicate ai_ask(+, +, 0, -).

%   ai_command(Command, MenuText, ArrowLabel)
%   The prompt of each command is in the [ai] section of the .ini. ArrowLabel
%   is none for the one whose answer is not a new idea.

ai_command(points,   "AI: suggest points to discuss",                "suggests").
ai_command(critique, "AI: counterarguments and logical weaknesses",  "attacked by").
ai_command(rewrite,  "AI: rewrite the selected text, or all of it",  none).
ai_command(evidence, "AI: supporting evidence in the .bib",          "supported by").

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
%   where to look for evidence; or none. Schema is none if the answer is not JSON: LaTeX would
%   have to double its backslashes there, and models forget it.

ai_question(Command, Doc, Title, Id, About, question(Command, About, Prompts, Schema)) :-
    config(ai, Command, Task),
    schema(Command, Schema),
    article_part(Doc, Title, Id, Part),
    string_length(Part, Used),
    findall(Prompt,
            ( about(About, Used, More),
              format(string(Prompt), "~w~n~n~w~w", [Part, More, Task]) ),
            Prompts).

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
schema(evidence, _{type:object, required:[evidence], properties:_{evidence:List}}) :-
    List = _{type:array, items:Item},
    Item = _{ type:object, required:[key, quote, reason],
              properties:_{ key:_{type:string}, quote:_{type:string},
                            reason:_{type:string} } }.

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
%   Answer is proposal(Title, Text), or proposal(Title, Text, Note), with Text in
%   LaTeX, passage(New, Warning) or nothing(Message). The words arrive one
%   at a time: when Continue fails, the connection is closed, which also stops
%   the model.

ai_ask(Model, question(Command, About, Prompts, Schema), Continue, Answer) :-
    maplist(chat(Model, Schema, Continue), Prompts, Texts),
    (   Schema == none
    ->  Texts = [Text],
        passage(About, Text, Answer)
    ;   catch(maplist(json_answer, Texts, Dicts), _, fail),
        (   Command == evidence
        ->  evidence(About, Dicts, Answer)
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

chat(Model, Schema, Continue, Prompt, Text) :-
    config(ai, role, Role),
    config(ai, context, Context),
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

%   Two texts are the same if their letters and digits are

letters(S0, S) :-
    string_lower(S0, S1),
    string_codes(S1, Cs0),
    include(letter, Cs0, Cs),
    string_codes(S, Cs).

letter(C) :- code_type(C, alnum).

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
    (   Open == "```", once(sub_string(S2, B, _, A, "\n"))     % ```latex
    ->  B < 10, sub_string(S2, _, A, 0, S3)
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

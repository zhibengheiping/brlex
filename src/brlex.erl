%% SPDX-License-Identifier: AGPL-3.0-only
-module(brlex).

-export([parse_transform/2]).

parse_transform([File, Module|Forms], Options) ->
    Rules =
        [ if is_atom(Rule) ->
                  {Rule, Rule};
             true ->
                  Rule
          end
          || {attribute, _, rule, Rule} <- Forms],
    {NameList, REList} = lists:unzip(Rules),

    {NameList1, _} =
        lists:mapfoldl(
          fun (Name, N) ->
                  {{N, Name}, N+1}
          end,
          0,
          NameList),

    NameMap = maps:from_list(NameList1),
    {EndMap, DFATrans} = brlex_dfa:from_list([ re2nfa(S) || S <- REList ]),

    EndMap1 = maps:map(fun(_, V) -> maps:get(V, NameMap) end, EndMap),

    Forms1 =
        [File, Module, {attribute, 1, dfa, {EndMap1, DFATrans}}|Forms] ++
        [{function, 1, token, 4,
          [{'clause', 1,
            [{var,3,'Bin'},{var,3,'LastEnd'},{var,3,'P'},{var,3,'S'}],
            [],
            [{'if', 1,
             [{clause, 1, [],
               [[{op, 1, '=<',
                  {call, 1, {atom, 1, byte_size}, [{var, 1, 'Bin'}]},
                  {var, 1, 'P'}}]],
               [{var, 1, 'LastEnd'}]},
              {clause, 1, [],
               [[{atom, 1, true}]],
               [{match, 1, {var, 1, 'C'},
                 {call, 1, {remote, 1, {atom, 1, binary}, {atom, 1, at}},
                  [{var, 1, 'Bin'}, {var, 1, 'P'}]}},
                {'case', 1, {var, 1, 'S'},
                 format_state(EndMap1, DFATrans)}]}]}]}]}
        ],

    case proplists:get_bool(verbose, Options) of
        true ->
            io:format(
              "After ~w:~n~s~n",
              [?MODULE, erl_prettypr:format(erl_syntax:form_list(Forms1))]);
        false ->
            ok
    end,

    Forms1.

re2nfa(Atom) when is_atom(Atom) ->
    S = atom_to_list(Atom),
    brlex_nfa:from_re([S]);
re2nfa(S) ->
    {ok, RE} = brlex_regex:parse(S),
    brlex_nfa:from_re(RE).

format_state(_EndMap, []) ->
    [{clause, 1,
      [{var, 1, '_'}],
      [],
      [{var, 1, 'LastEnd'}]}];
format_state(EndMap, [{From, Moves}|Rest]) ->
    [{clause, 1,
      [{integer, 1, From}],
      [],
      [{'if', 1, format_move(EndMap, Moves)}]}
     |format_state(EndMap, Rest)].

format_move(_EndMap, []) ->
    [{clause, 1,
      [],
      [[{atom, 1, true}]],
      [{var, 1, 'LastEnd'}]}];
format_move(EndMap, [{RangeList, To}|Rest]) ->
    [{clause, 1, [],
      [ [{op, 1, '=<', {integer, 1, X}, {var, 1, 'C'}},
         {op, 1, '=<', {var, 1, 'C'}, {integer, 1, Y}}
        ]
        || {X, Y} <- RangeList],
      [{call, 1, {atom, 1, token},
        [{var, 1, 'Bin'},
         case maps:find(To, EndMap) of
             error ->
                 {var, 1, 'LastEnd'};
             {ok, Name} ->
                 {tuple, 1, [{atom, 1, ok}, {atom, 1, Name}, {op, 1, '+', {var, 1, 'P'}, {integer, 1, 1}}]}
         end,
         {op, 1, '+', {var, 1, 'P'}, {integer, 1, 1}},
         {integer, 1, To}
        ]
       }]}
    |format_move(EndMap, Rest)].

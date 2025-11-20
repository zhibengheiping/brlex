%% SPDX-License-Identifier: AGPL-3.0-only
-module(brlex_nfa).

-export([from_re/1]).

-export(
   [union/1,
    to_dfa/1]).

from_re(RE) ->
    {Final, Trans} = construct(RE),
    {Final, Trans}.

construct([E]) ->
    construct_concat(E);
construct(RE) ->
    %% 1 ... N1 -> 2 ... N1+1
    %% 1 ... N2 ->            N1+1+1 + ... N1+1+N2
    %% ...
    {Max, Start, End, Trans} = union([construct_concat(A) || A <- RE]),
    {Max+1, [{1, e, S} || S <- Start] ++ [{S, e, Max+1} || S <- End ] ++ Trans}.

shift({Final, Trans}, N) ->
    {Final+N, [{From+N, Set, To+N} || {From, Set, To} <- Trans]}.

union(List) ->
    union(List, 1).

union([], N) ->
    {N, [], [], []};
union([H|T], N) ->
    {Final, Trans} = shift(H, N),
    {Max, Start, End, Rest} = union(T, Final),
    {Max, [N+1|Start], [Final|End], Trans ++ Rest}.

construct_concat([E]) ->
    construct_atom(E);
construct_concat(List) ->
    construct_concat(List, 1).

construct_concat([], N) ->
    {N, []};
construct_concat([H|T], N) ->
    {Final, Trans} = shift(construct_atom(H), N-1),
    {Max, Rest} = construct_concat(T, Final),
    {Max, Trans++Rest}.

repeat(NFA, Times) ->
    repeat(NFA, Times, 1).

repeat(_, 0, N) ->
    {N, []};
repeat(NFA, Times, N) ->
    {Final, Trans} = shift(NFA, N-1),
    {Max, Rest} = repeat(NFA, Times-1, Final),
    {Max, Trans++Rest}.

repeat_opt(NFA, Times) ->
    repeat_opt(NFA, Times, 1).

repeat_opt(_, 0, N) ->
    {N, []};
repeat_opt(NFA, Times, N) ->
    {Final, Trans} = shift(NFA, N-1),
    {Max, Rest} = repeat_opt(NFA, Times-1, Final),
    {Max, [{N, e, Max}|Trans++Rest]}.

construct_atom({repeat, X, infinity, A}) ->
    E = construct_atom(A),
    {Final1, Trans1} = repeat(E, X),
    {Final2, Trans2} = shift(E, Final1),
    {Final2+1,
     [{Final1, e, Final1+1},
      {Final2, e, Final1},
      {Final1+1, e, Final2+1}
     |Trans1 ++ Trans2]};
construct_atom({repeat, X, Y, A}) ->
    E = construct_atom(A),
    {Final1, Trans1} = repeat(E, X),
    {Final2, Trans2} = shift(repeat_opt(E, Y-X), Final1-1),
    {Final2, Trans1++Trans2};
construct_atom({group, E}) ->
    construct(E);
construct_atom({set, Set}) ->
    {2, [{1, Set, 2}]};
construct_atom(C) when is_integer(C) ->
    {2, [{1, [{C,C}], 2}]}.

closure(List) ->
    closure(List, #{}, #{}).

closure([], FromMap, _ToMap) ->
    FromMap;
closure([{From, To}|Rest], FromMap, ToMap) ->
    FromList = maps:get(From, FromMap, []),
    case lists:member(To, FromList) of
        true ->
            closure(Rest, FromMap, ToMap);
        false ->
            closure(
              [{From, T} || T <- maps:get(To, FromMap, [])]
              ++ [{F, To} || F <- maps:get(From, ToMap, [])]
              ++ Rest,
              FromMap#{From => [To|FromList]},
              ToMap#{To => [From|maps:get(To, ToMap, [])]})
    end.

epsilon_closure(Trans) ->
    closure([ {From, To} || {From, e, To} <- Trans ]).

eliminate_epsilon(Trans) ->
    eliminate_epsilon(Trans, epsilon_closure(Trans)).

eliminate_epsilon(Trans, Closure) ->
    Trans1 = [ T || T = {_,A,_} <- Trans, A =/= e ],
    Moves = to_moves(Trans1),
    [ {From, A, To}
      || {From, States} <- maps:to_list(Closure),
         State <- States,
         {A, To} <- maps:get(State, Moves, [])
    ] ++ Trans1.

to_moves(Trans) ->
    maps:groups_from_list(
      fun ({From, _, _}) -> From end,
      fun ({_, Set, To}) -> {Set, To} end,
      Trans).

to_dfa(Trans) ->
    Closure = epsilon_closure(Trans),

    NFAMoves =
        maps:map(
          fun (_, Value) ->
                  merge_moves([{Set, ordsets:from_list([To])} || {Set, To} <- Value])
          end,
          to_moves(eliminate_epsilon(Trans, Closure))),

    Start = ordsets:from_list([1]),
    DFAMoves = to_dfa(NFAMoves, #{}, [Start]),

    {NumberList, _} =
        lists:mapfoldl(
          fun (S, N) -> {{S, N}, N+1} end,
          2,
          maps:keys(maps:without([Start], DFAMoves))),
    NumberList1 = [{Start, 1}|NumberList],
    NumberMap = maps:from_list(NumberList1),

    {[{N,
       lists:usort(
         [State
          || S <- States,
             State <- [S|maps:get(S, Closure, [])]])}
      || {States, N} <- NumberList1],
     [ {maps:get(From, NumberMap),
        [ {Set, maps:get(To, NumberMap)} || {Set, To} <- Moves ]}
       || {From, Moves} <- maps:to_list(DFAMoves) ]}.


to_dfa(_, DFAMoves, []) ->
    DFAMoves;
to_dfa(NFAMoves, DFAMoves, [H|T]) ->
    case DFAMoves of
        #{ H := _} ->
            to_dfa(NFAMoves, DFAMoves, T);
        _ ->
            Moves = merge_moves(lists:append([maps:get(S, NFAMoves, []) || S <- H])),
            to_dfa(NFAMoves, DFAMoves#{ H => Moves}, [To||{_,To}<-Moves]++T)
    end.

merge_moves(List) ->
    brlex_group_map:from_list(List).

-ifdef(TEST).
-include_lib("eunit/include/eunit.hrl").

construct_test_() ->
    [?_assertEqual(
        {4,
         [{1,[{0,0}],2},
          {2,[{1,1}],3},
          {3,[{2,2}],4}]}, construct([[0,1,2]])),
     ?_assertEqual(
        {11,
         [{1,e,2},
          {1,e,5},
          {1,e,8},
          {4,e,11},
          {7,e,11},
          {10,e,11},
          {2,[{0,0}],3},
          {3,[{0,0}],4},
          {5,[{1,1}],6},
          {6,[{1,1}],7},
          {8,[{2,2}],9},
          {9,[{2,2}],10}]},
        construct([[0,0],[1,1],[2,2]])),
     ?_assertEqual(
        {5,
         [{1,[{0,0}],2},
          {2,[{1,1}],3},
          {3,[{2,2}],4},
          {4,[{3,3}],5}]},
        construct([[0, {group, [[1,2]]}, 3]])),
     ?_assertEqual(
        {10,
         [{1,[{0,0}],2},
          {2,e,3},
          {2,e,6},
          {5,e,9},
          {8,e,9},
          {3,[{1,1}],4},
          {4,[{2,2}],5},
          {6,[{3,3}],7},
          {7,[{4,4}],8},
          {9,[{5,5}],10}]},
        construct([[0, {group, [[1,2],[3,4]]}, 5]])),
     ?_assertEqual({2, []}, construct([])),
     ?_assertEqual(
        {3,
         [{1,[{0,0}],2},
          {2,[{0,0}],3}]},
        construct([[{repeat, 2, 2, 0}]])),
     ?_assertEqual({1, []}, construct([[{repeat, 0, 0, 0}]])),
     ?_assertEqual(
        {4,
         [{1,[{0,0}],2},
          {2,e,4},
          {2,[{0,0}],3},
          {3,e,4},
          {3,[{0,0}],4}]},
        construct([[{repeat, 1, 3, 0}]])),
     ?_assertEqual(
        {4,
         [{1,e,4},
          {1,[{0,0}],2},
          {2,e,4},
          {2,[{0,0}],3},
          {3,e,4},
          {3,[{0,0}],4}]},
        construct([[{repeat, 0, 3, 0}]])),
     ?_assertEqual(
        {4,
         [{1,e,2},
          {3,e,1},
          {2,e,4},
          {2,[{0,0}],3}]},
        construct([[{repeat, 0, infinity, 0}]])),
     ?_assertEqual(
        {6,
         [{3,e,4},
          {5,e,3},
          {4,e,6},
          {1,[{0,0}],2},
          {2,[{0,0}],3},
          {4,[{0,0}],5}]},
        construct([[{repeat, 2, infinity, 0}]]))].

construct_atom_test_() ->
    [?_assertEqual({2, [{1,[{0,0}],2}]}, construct_atom(0)),
     ?_assertEqual({2, [{1,[{0,3}],2}]}, construct_atom({set, [{0,3}]}))].

closure_to_list(Map) ->
    lists:usort(
      [ {Key, Value}
        || {Key, Values} <- maps:to_list(Map),
           Value <- Values]).

closure_test_() ->
    [?_assertEqual([{1,2},{1,3},{1,4},{1,5},{2,3},{2,4},{2,5},{3,4},{3,5},{4,5}],
                   closure_to_list(closure([{2,3},{3,4},{1,2},{4,5}]))),
     ?_assertEqual([{2,2},{2,3},{2,4},{3,2},{3,3},{3,4},{4,2},{4,3},{4,4}],
                   closure_to_list(closure([{2,3},{3,4},{4,2}])))].

eliminate_epsilon_test_() ->
    [?_assertEqual(
        [{2,0,2},
         {1,0,2}],
        eliminate_epsilon([{1,0,2},{2,e,1}])),
     ?_assertEqual(
        [{1,2,4},
         {1,1,3},
         {2,2,4},
         {1,0,2},
         {2,1,3},
         {3,2,4}],
        eliminate_epsilon([{1,0,2},{2,1,3},{3,2,4},{1,e,2},{2,e,3}]))].


to_dfa_test_() ->
    [?_assertEqual(
        {[{1,[1]},{2,[2]}],
         [{1,[{[{0,2}],2}]},{2,[]}]},
        to_dfa([{1,[{0,0}],2},{1,[{1,1}],2},{1,[{2,2}],2}])),
     ?_assertEqual(
        {[{1,[1]},{2,[2]},{3,[2,3]},{4,[3]}],
         [{1,[{[{0,0}],2},{[{1,2}],3},{[{3,3}],4}]},
          {2,[]},
          {3,[]},
          {4,[]}]},
        to_dfa([{1,[{0,2}],2},{1,[{1,3}],3}]))].

-endif.

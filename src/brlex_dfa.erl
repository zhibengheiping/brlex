%% SPDX-License-Identifier: AGPL-3.0-only
-module(brlex_dfa).

-export([from_list/1]).

from_list(List) ->
    {_, Start, End, NFATrans} = brlex_nfa:union(List),
    {StateMap, DFATrans} = brlex_nfa:to_dfa([{1, e, S} || S <- Start] ++ NFATrans),

    {NFAEndList, _ } = lists:mapfoldl(fun (S, N) -> {{S, N}, N+1} end, 0, End),
    NFAEndMap = maps:from_list(NFAEndList),

    DFAEndMap =
        maps:from_list(
          lists:filtermap(
            fun({DFAState, NFAStates}) ->
                    case ordsets:intersection(NFAStates, End) of
                        [] ->
                            false;
                        [H|_] ->
                            {true, {DFAState, maps:get(H, NFAEndMap)}}
                    end
            end,
            StateMap)),

    EndGroups =
        [ States
          || {_, States} <-
                 lists:usort(
                   maps:to_list(
                     maps:groups_from_list(
                       fun({_, E}) -> E end,
                       fun({S, _}) -> S end,
                       maps:to_list(DFAEndMap)))) ],

    OtherStates =
        lists:filter(
          fun(S) -> not maps:is_key(S, DFAEndMap) end,
          [ From || {From, _} <- DFATrans ]),

    {Groups, DFATrans1} = minimize(DFATrans, [OtherStates|EndGroups]),

    GroupMap =
        maps:groups_from_list(
          fun({_, E}) -> E end,
          fun({S, _}) -> S end,
          maps:to_list(Groups)),

    EndMap =
        maps:filtermap(
          fun(_, States) ->
                  case lists:filtermap(
                         fun (S) ->
                                 case maps:find(S, DFAEndMap) of
                                     error ->
                                         false;
                                     {ok, Value} ->
                                         {true, Value}
                                 end
                         end,
                         States) of
                      [] ->
                          false;
                      Ends when length(States) =:= length(Ends) ->
                          [E] = lists:usort(Ends),
                          {true, E}
                  end
          end,
          GroupMap),

    {EndMap, DFATrans1}.


minimize(Trans, Groups) ->
    {GroupList, _} =
        lists:mapfoldl(
          fun (States, N) ->
                  case lists:member(1, States) of
                      true ->
                          {[{S, 1} || S <- States], N};
                      false ->
                          {[{S, N} || S <- States], N+1}
                  end
          end,
          2,
          Groups),
    GroupMap = maps:from_list(lists:append(GroupList)),

    Trans1 =
        [ { From,
            brlex_group_map:compact([{Set, maps:get(To, GroupMap)} || {Set, To} <- Moves ])
          }
          || {From, Moves} <- Trans ],

    case refine(maps:from_list(Trans1), Groups) of
        Groups ->
            {GroupMap,
             maps:to_list(
               maps:from_list(
                 [{maps:get(From, GroupMap), Moves}
                  || {From, Moves} <- Trans1]))};
        Groups1 ->
            minimize(Trans, Groups1)
    end.

refine(Trans, Groups) ->
    lists:append(
      [ case States of
            [_] ->
                [States];
            _ ->
                lists:usort(
                  maps:values(
                    maps:groups_from_list(
                      fun (S) -> maps:get(S, Trans) end,
                      fun (S) -> S end,
                      States)))
        end
        || States <- Groups ]).


-ifdef(TEST).
-include_lib("eunit/include/eunit.hrl").

minimize_test_() ->
    Test =
        fun(Trans, Groups) ->
                {GroupMap, Trans1} = minimize(Trans, Groups),
                {maps:to_list(GroupMap), Trans1}
        end,

    [?_assertEqual(
        {[{1,1},{2,2},{3,2},{4,3}],
         [{1,[{[{0,1}],2}]},{2,[{[{0,0}],3}]}]},
        Test(
          [{1,[{[{0,0}],2},
               {[{1,1}],3}]},
           {2,[{[{0,0}],4}]},
           {3,[{[{0,0}],4}]}],
          [[1,2,3],[4]]))].
-endif.

%% SPDX-License-Identifier: AGPL-3.0-only
-module(brlex_group_map).

-export(
   [ from_list/1,
     compact/1
   ]).

from_list(List) ->
    compact(lists:foldl(fun add_entry/2, [], List)).

add_entry(M, []) ->
    [M];
add_entry({S1, V1}=M, [H={S2, V2}|T]) ->
    Intersection = brlex_range_list:intersection(S1, S2),

    case brlex_range_list:is_empty(Intersection) of
        true ->
            [H|add_entry(M,T)];
        false ->
            S1Rest = brlex_range_list:subtract(S1, Intersection),
            S2Rest = brlex_range_list:subtract(S2, Intersection),

            T1 =
                case brlex_range_list:is_empty(S1Rest) of
                    true ->
                        T;
                    false ->
                        add_entry({S1Rest, V1}, T)
                end,

            H1 =
                {Intersection, ordsets:union(V1, V2)},

            case brlex_range_list:is_empty(S2Rest) of
                true ->
                    [H1|T1];
                false ->
                    [{S2Rest, V2}, H1|T1]
            end
    end.

compact(List) ->
    [ { lists:foldl(fun brlex_range_list:union/2, brlex_range_list:new(), Sets), To}
      || {To, Sets} <-
             maps:to_list(
               maps:groups_from_list(
                 fun({_, To}) -> To end,
                 fun({Set, _}) -> Set end,
                 List))].

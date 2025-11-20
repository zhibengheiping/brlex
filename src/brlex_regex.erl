%% SPDX-License-Identifier: AGPL-3.0-only
-module(brlex_regex).

-feature(maybe_expr, enable).

-export(
   [ parse/1,
     simplify/1
   ]).

parse(S) ->
    case re(S) of
        {ok, Pattern, []} ->
            {ok, simplify(Pattern)};
        _ ->
            error
    end.

re(S) ->
    maybe
        {ok, H, S1} ?= seq(S),
        {ok, T, S2} ?= re_tail(S1),
        {ok, [H|T], S2}
    end.

re_tail([$||S]) ->
    re(S);
re_tail(S) ->
    {ok, [], S}.

seq([C|S])
  when C =/= $(, C =/= $), C =/= $[, C =/= $],
       C =/= $+, C =/= $*, C =/= $?, C =/= $|,
       C =/= ${, C =/= $}, C =/= $., C =/= $\\ ->
    repeat(C, S);
seq([$\\, C|S])
  when C =:= $(; C =:= $); C =:= $[; C =:= $];
       C =:= $+; C =:= $*; C =:= $?; C =:= $|;
       C =:= ${; C =:= $}; C =:= $.; C =:= $\\ ->
    repeat(C, S);
seq([$(|S]) ->
    maybe
        {ok, E, [$)|S1]} ?= re(S),
        repeat({group, E}, S1)
    end;
seq([$[, $^|S]) ->
    maybe
        {ok, E, S1} ?= set(S),
        Set = brlex_range_list:subtract([{0,255}], brlex_range_list:from_list(E)),
        repeat({set, Set}, S1)
    end;
seq([$[|S]) ->
    maybe
        {ok, E, S1} ?= set(S),
        repeat({set, brlex_range_list:from_list(E)}, S1)
    end;
seq(S) ->
    {ok, [], S}.

repeat(E, [$+|S]) ->
    repeat({repeat, 1, infinity, E}, S);
repeat(E, [$*|S]) ->
    repeat({repeat, 0, infinity, E}, S);
repeat(E, [$?|S]) ->
    repeat({repeat, 0, 1, E}, S);
repeat(E, [${|S]) ->
    case integer(0, S) of
        {ok, X, [$,|S1]} ->
            {ok, Y, S2} =
                case S1 of
                    [C|_] when $0 =< C, C =< $9 ->
                        integer(0, S1);
                    _ ->
                        {ok, infinity, S1}
                end,
            case S2 of
                [$}|S3] ->
                    repeat({repeat, X, Y, E}, S3);
                _ ->
                    error
            end;
        _ ->
            error
    end;
repeat(E, S) ->
    maybe
        {ok, T, S1} ?= seq(S),
        {ok, [E|T], S1}
    end.

integer(N, [C|S]) when $0 =< C, C =< $9 ->
    integer(N*10 + C - $0, S);
integer(N, S) ->
    {ok, N, S}.


set([C|S]) when C =/= $\\, C =/= $[, C =/= $] ->
    range(C, S);
set([$\\, C|S]) when C =:= $\\; C =:= $[; C =:= $] ->
    range(C,S);
set([$]|S]) ->
    {ok, [], S}.


range(C1, [$-, C2|S]) when C2 =/= $\\, C2 =/= $[, C2 =/= $] ->
    maybe
        {ok, T, S1} ?= set(S),
        {ok, [{C1, C2}|T], S1}
    end;
range(C1, [$-, C2|S]) when C2 =:= $\\; C2 =:= $[; C2 =:= $] ->
    maybe
        {ok, T, S1} ?= set(S),
        {ok, [{C1, C2}|T], S1}
    end;
range(C, S) ->
    maybe
        {ok, T, S1} ?= set(S),
        {ok, [{C, C}|T], S1}
    end.


simplify(RE) ->
    RE1 = lists:append([simplify_seq(Seq) || Seq <- RE]),
    Set =
        brlex_range_list:from_list(
          lists:append(
            [case Seq of
                 [{set, Set}] ->
                     Set;
                 [C] when is_integer(C) ->
                     [{C,C}];
                 _ ->
                     []
             end
             || Seq <- RE1])),

    Others =
        [Seq
         || Seq <- RE1,
            case Seq of
                [{set, _}] ->
                    false;
                [C] when is_integer(C) ->
                    false;
                _ ->
                    true
            end
        ],

    case Set of
        [] ->
            Others;
        [{X,X}] ->
            [[X]|Others];
        _ ->
            [[{set, Set}]|Others]
    end.


simplify_seq([{group, G}]) ->
    simplify(G);
simplify_seq(Seq) ->
    Seq1 = [ simplify_elem(E) || E <- Seq ],
    case lists:any(
           fun ({group, []}) -> true;
               ({set, []}) -> true;
               (_) -> false
           end,
           Seq1)
    of
        true ->
            [];
        false ->
            [Seq1]
    end.

simplify_elem({repeat, X, Y, E}) ->
    {repeat, X, Y, simplify_elem(E)};
simplify_elem({group, RE}) ->
    case simplify(RE) of
        [[E]] ->
            E;
        G ->
            {group, G}
    end;
simplify_elem({set, [{X,X}]}) ->
    X;
simplify_elem(E) ->
    E.

-ifdef(TEST).
-include_lib("eunit/include/eunit.hrl").

re_test_() ->
    [?_assertEqual({ok, [[$\\]], []}, re("\\\\")),
     ?_assertEqual({ok, [[$a],[$b],[$c]], []}, re("a|b|c")),
     ?_assertEqual({ok, [[$a,$b,$c]], []}, re("abc")),
     ?_assertEqual({ok, [[{repeat, 1, infinity, $a}]], []}, re("a+")),
     ?_assertEqual({ok, [[{repeat, 0, infinity, $a}]], []}, re("a*")),
     ?_assertEqual({ok, [[{repeat, 0, 1, $a}]], []}, re("a?")),
     ?_assertEqual({ok, [[{repeat, 0, 1, $a}]], []}, re("a{0,1}")),
     ?_assertEqual({ok, [[{repeat, 0, infinity, $a}]], []}, re("a{0,}")),
     ?_assertEqual({ok, [[{group, [[$a]]}]], []}, re("(a)")),
     ?_assertEqual({ok, [[{set, [{$0,$9},{$a,$a}]}]], []}, re("[0-9a]")),
     ?_assertEqual({ok, [[{set, [{$0,$9}]}]], []}, re("[0-56-9]")),
     ?_assertEqual({ok, [[{set, [{$0,$9}]}]], []}, re("[0-65-9]")),
     ?_assertEqual({ok, [[{set, [{$\\,$\\}]}]], []}, re("[\\\\]"))].

parse_test_() ->
    [?_assertEqual({ok, [[{set, [{$0,$9}]}]]}, parse("[0-4]|5|[6-9]")),
     ?_assertEqual({ok, [[{set, [{$0,$9},{$a,$a}]}]]}, parse("[0-4]|5|[6-9]|a")),
     ?_assertEqual({ok, [[{set, [{$1,$1},{$3,$3},{$5,$5},{$a,$a},{$c,$c},{$e,$e}]}]]}, parse("(a|c|e)|(1|3|5)")),
     ?_assertEqual({ok, [[$a, $5]]}, parse("a[5-5]")),
     ?_assertEqual({ok, []}, parse("a[]")),
     ?_assertEqual({ok, []}, parse("a([])")),
     ?_assertEqual({ok, [[$a, {group, [[$b,$c],[$d,$e]]}]]}, parse("a((bc|de))")),
     ?_assertEqual({ok, [[$a, $b]]}, parse("(a)b"))].

-endif.

%% SPDX-License-Identifier: AGPL-3.0-only
-module(lex_tests).

-feature(maybe_expr, enable).

-compile({parse_transform, brlex}).

-export([tokens/1]).

-rule({'let', "let"}).
-rule({fn, "fn"}).
-rule({id, "[a-zA-Z_][a-zA-Z0-9_]*"}).


tokens(Bin) ->
    tokens(Bin, 0).

tokens(Bin, S) ->
    if byte_size(Bin) =< S ->
            {ok, []};
       true ->
            maybe
                {ok, Name, E} ?= token(Bin, error, S, 1),
                H = {Name, binary:part(Bin, S, E-S)},
                {ok, T} ?= tokens(Bin, E),
                {ok, [H|T]}
            end
    end.

-ifdef(TEST).
-include_lib("eunit/include/eunit.hrl").

tokens_test_() ->
    [?_assertEqual(
        {ok, [{fn, <<"fn">>}]},
        tokens(<<"fn">>)
       ),
     ?_assertEqual(
        {ok, [{'let', <<"let">>}]},
        tokens(<<"let">>)
       ),
     ?_assertEqual(
        {ok, [{id, <<"f">>}]},
        tokens(<<"f">>)
       ),
     ?_assertEqual(
        {ok, [{id, <<"l">>}]},
        tokens(<<"l">>)
       ),
     ?_assertEqual(
        {ok, [{id, <<"le">>}]},
        tokens(<<"le">>)
       ),
     ?_assertEqual(
        {ok, [{id, <<"fnn">>}]},
        tokens(<<"fnn">>)
       ),
     ?_assertEqual(
        {ok, [{id, <<"lett">>}]},
        tokens(<<"lett">>)
       )
    ].
-endif.

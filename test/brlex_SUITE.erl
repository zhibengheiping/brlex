%% SPDX-License-Identifier: AGPL-3.0-only
-module(brlex_SUITE).

-include_lib("common_test/include/ct.hrl").
-compile(export_all).

all() ->
    [eunit].

eunit(Config) ->
    Datadir = ?config(data_dir, Config),
    Privdir = ?config(priv_dir, Config),

    Erls =
        [ filename:join(Datadir, Name)
          || Name <- filelib:wildcard("*.erl", Datadir) ],

    up_to_date =
        make:files(
          Erls,
          [{outdir, Privdir},
           {d, 'TEST'}]),

    ok =
        eunit:test(
          [{application, brlex},
           {dir, Privdir}],
          [verbose]).

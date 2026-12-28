-- | The v1.9 scoreboard: run the ground-truth corpus on every backend and the
--   Z3/CVC5 agreement check, and print one table. Run through scripts/scoreboard.sh.
--
--   Options: -T SECONDS (per-check solver limit, default 10), -j JOBS (parallel
--   runs, default = capabilities), -b BACKENDS (comma list, default all),
--   --details (print every non-right pair), --no-agreement,
--   --write-known-wrong FILE, --write-disagreements FILE.
module Main (main) where

import Control.Monad (forM, forM_, when)
import Data.List (intercalate, isPrefixOf, sortOn)
import System.Environment (getArgs)
import System.Exit (exitFailure)
import System.IO (hFlush, hPutStrLn, stderr, stdout)
import Text.Printf (printf)

import CorpusRunner

data Opts = Opts
    { oSecs     :: Int
    , oJobs     :: Int
    , oBackends :: [Backend]
    , oDetails  :: Bool
    , oAgree    :: Bool
    , oWriteKW  :: Maybe FilePath
    , oWriteDis :: Maybe FilePath
    }

parseOpts :: [String] -> Either String Opts
parseOpts = go (Opts 10 0 allBackends False True Nothing Nothing)
  where
    go o [] = Right o
    go o ("-T" : n : r) = readInt n >>= \v -> go o { oSecs = v } r
    go o ("-j" : n : r) = readInt n >>= \v -> go o { oJobs = v } r
    go o ("-b" : bs : r) = mapM pb (splitOn ',' bs) >>= \v -> go o { oBackends = v } r
    go o ("--details" : r) = go o { oDetails = True } r
    go o ("--no-agreement" : r) = go o { oAgree = False } r
    go o ("--write-known-wrong" : f : r) = go o { oWriteKW = Just f } r
    go o ("--write-disagreements" : f : r) = go o { oWriteDis = Just f } r
    go _ (a : _) = Left ("unknown argument " ++ show a)
    readInt s = case reads s of
        [(v, "")] | v > 0 -> Right v
        _ -> Left ("expected a positive integer, got " ++ show s)
    pb s = maybe (Left ("unknown backend " ++ show s)) Right (parseBackend s)

splitOn :: Char -> String -> [String]
splitOn c s = case break (== c) s of
    (a, []) -> [a]
    (a, _ : rest) -> a : splitOn c rest

main :: IO ()
main = do
    args <- getArgs
    opts <- either (\e -> hPutStrLn stderr e >> exitFailure) return (parseOpts args)
    files <- listCorpusFiles
    exps <- forM files $ \f -> readExpectation f >>= either (\e -> hPutStrLn stderr e >> exitFailure) (return . (,) f)
    let scored = [ (f, e) | (f, e) <- exps, expVerdict e /= Nothing || not (null (expProves e)) ]
    avail <- forM (oBackends opts) $ \b -> (,) b <$> backendAvailable b
    let backends = [ b | (b, True) <- avail ]
    forM_ [ b | (b, False) <- avail ] $ \b -> hPutStrLn stderr ("skipping " ++ backendName b ++ ": not on PATH")
    hPutStrLn stderr ("corpus: " ++ show (length scored) ++ " scored files x " ++ show (length backends)
                      ++ " backends, -T " ++ show (oSecs opts))
    results <- parallelMapIO (oJobs opts) (\(b, (f, e)) -> runCase (oSecs opts) b f e)
                             [ (b, fe) | b <- backends, fe <- scored ]

    agreement <- if oAgree opts && all (`elem` backends) [BZ3, BCVC5]
        then do
            afiles <- listAgreementFiles
            hPutStrLn stderr ("agreement: " ++ show (length afiles) ++ " files on z3 and cvc5")
            views <- parallelMapIO (oJobs opts) (\(b, f) -> (,) (b, f) . agreeView <$> observe b (oSecs opts) [] True [] f)
                                   [ (b, f) | f <- afiles, b <- [BZ3, BCVC5] ]
            let look b f = lookup (b, f) views
                dis = [ (f, z, c) | f <- afiles, Just z <- [look BZ3 f], Just c <- [look BCVC5 f], disagree z c ]
            return (Just (length afiles, dis))
        else return Nothing

    putStrLn ""
    putStrLn ("Scoreboard (-T " ++ show (oSecs opts) ++ "s per check)")
    putStrLn ""
    printf "| %-8s | %5s | %5s | %7s | %5s | %7s | %5s |\n"
        ("backend" :: String) ("right" :: String) ("wrong" :: String) ("unknown" :: String)
        ("error" :: String) ("timeout" :: String) ("total" :: String)
    putStrLn "|----------|-------|-------|---------|-------|---------|-------|"
    forM_ backends $ \b -> do
        let rs = [ r | r <- results, crBackend r == b ]
            n o = length [ () | r <- rs, crOutcome r == o ]
        printf "| %-8s | %5d | %5d | %7d | %5d | %7d | %5d |\n"
            (backendName b) (n ORight) (n OWrong) (n OUnknown) (n OError) (n OTimeout) (length rs)
    putStrLn ""
    printf "Corpus size: %d files with a stated answer (%d in test/corpus, %d conflict fixtures)\n"
        (length scored)
        (length [ () | (f, _) <- scored, "test/corpus/" `isPrefixOf` f ])
        (length [ () | (f, _) <- scored, not ("test/corpus/" `isPrefixOf` f) ])
    case agreement of
        Nothing -> putStrLn "Z3/CVC5 disagreements: not measured (needs both z3 and cvc5)"
        Just (n, dis) -> do
            printf "Z3/CVC5 disagreements: %d of %d files\n" (length dis) n
            forM_ dis $ \(f, z, c) -> putStrLn ("  " ++ f ++ "\n    z3:   " ++ show z ++ "\n    cvc5: " ++ show c)
    let slowest = take 5 (reverse (sortOn crSeconds results))
    putStrLn ("Slowest runs: " ++ intercalate ", "
        [ printf "%s/%s %.1fs" (crFile r) (backendName (crBackend r)) (crSeconds r) | r <- slowest ])
    when (oDetails opts) $ do
        putStrLn ""
        putStrLn "Non-right pairs:"
        forM_ [ r | r <- results, crOutcome r /= ORight ] $ \r ->
            printf "  %-7s %-8s %s: %s\n" (outcomeName (crOutcome r)) (backendName (crBackend r)) (crFile r) (crDetail r)
    case oWriteKW opts of
        Nothing -> return ()
        Just path -> do
            let wrong = [ r | r <- results, crOutcome r == OWrong ]
            writeFile path $ unlines $
                [ "# (file, backend) pairs whose verdict is wrong today. Generated by"
                , "# scripts/scoreboard.sh --write-known-wrong; CorpusSpec fails on a wrong verdict"
                , "# not listed here and on a listed pair that is now right, so this list only shrinks."
                ] ++ [ crFile r ++ " " ++ backendName (crBackend r) ++ "  # " ++ crDetail r | r <- wrong ]
            hPutStrLn stderr ("wrote " ++ show (length wrong) ++ " pairs to " ++ path)
    case (oWriteDis opts, agreement) of
        (Just path, Just (_, dis)) -> do
            writeFile path $ unlines $
                [ "# Files where Z3 and CVC5 disagree today (SAT vs UNSAT, error vs answer, or"
                , "# different empty concepts). Generated by scripts/scoreboard.sh"
                , "# --write-disagreements; CorpusSpec fails on a new disagreement and on a listed"
                , "# file that now agrees, so this list only shrinks."
                ] ++ [ f ++ "  # z3: " ++ show z ++ " / cvc5: " ++ show c | (f, z, c) <- dis ]
            hPutStrLn stderr ("wrote " ++ show (length dis) ++ " files to " ++ path)
        (Just _, Nothing) -> hPutStrLn stderr "agreement not measured; disagreement list not written"
        _ -> return ()
    hFlush stdout


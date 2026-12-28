-- | Running an external solver within the deadline and reading what it printed.
module Solver.Process
    ( Finished(..)
    , runFinished
    , runBinary
    , wallClockGraceSeconds
    , classifyOutput
    , timedOutOutput
    , Verdict(..)
    , smtVerdicts
    , singleVerdict
    , vampireFailure
    , trim
    , trimStart
    ) where

import Solver.Types
import System.Process (CreateProcess(..), StdStream(..), proc, withCreateProcess, waitForProcess)
import System.Exit (ExitCode(..))
import System.IO (Handle, hClose, hGetLine, hPutStr)
import System.IO.Error (isDoesNotExistError, isEOFError)
import System.Timeout (timeout)
import Control.Concurrent (forkIO, killThread)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, readMVar)
import Control.Exception (IOException, finally, throwIO, try)
import Data.Char (toLower)
import Data.IORef (IORef, modifyIORef', newIORef, readIORef)
import Data.List (isInfixOf, isPrefixOf)

trimStart :: String -> String
trimStart = dropWhile (`elem` (" \t\r\n" :: String))

-- | Decide whether a finished solver run produced a usable answer.
-- A leading sat/unsat/unknown verdict is kept even with a non-zero exit (e.g. get-model after unsat).
-- Fail closed: an SMT-LIB @(error@ line other than a get-model or get-unsat-core refusal that
-- follows a verdict, and any Vampire parse failure, make the whole run a solver failure. The
-- solver carries on after a rejected assertion and answers for the rest, so such a verdict
-- would be about a different theory than the one that was sent.
classifyOutput :: String -> ExitCode -> String -> String -> Either RunFailure String
classifyOutput label code out err
    -- cvc5 --tlimit: "cvc5 interrupted by timeout." on stderr, empty stdout, SIGABRT exit.
    | cvc5TimedOut err = Right (timedOutOutput label)
    | Just why <- vampireFailure out = Left (SolverFailed (label ++ " could not read the problem: " ++ why ++ "\n" ++ trimStart (out ++ err)))
    | Left bad <- smtVerdicts out = Left (SolverFailed (label ++ " reported an error: " ++ bad ++ "\n" ++ trimStart (out ++ err)))
    | any (`isInfixOf` out) ["SZS status", "SZS output"] = Right out
    | any (`elem` ["sat", "unsat", "unknown", "timeout"]) (map trim (lines out)) = Right out
    | code == ExitSuccess = Right out
    | otherwise = Left (SolverFailed (label ++ " failed (" ++ show code ++ "):\n" ++ trimStart (out ++ err)))

-- | cvc5 --tlimit reports its own time limit on stderr.
cvc5TimedOut :: String -> Bool
cvc5TimedOut = isInfixOf "interrupted by timeout"

trim :: String -> String
trim = reverse . trimStart . reverse . trimStart

-- | A verdict line of an SMT-LIB solver.
data Verdict = VSat | VUnsat | VUnknown
    deriving (Eq, Show)

-- | The verdict lines of SMT-LIB output, in order. Left carries the first error line that is
--   not a refusal of get-model or get-unsat-core right after a verdict. z3 prints @timeout@
--   when -T expires; that is an unknown.
smtVerdicts :: String -> Either String [Verdict]
smtVerdicts = go False . map trim . lines
  where
    go _ [] = Right []
    go afterVerdict (l : ls)
        | Just v <- verdictOf l = (v :) <$> go True ls
        | "(error" `isPrefixOf` l =
            if afterVerdict && benignRefusal l then go True ls else Left l
        | otherwise = go False ls
    verdictOf "sat"     = Just VSat
    verdictOf "unsat"   = Just VUnsat
    verdictOf "unknown" = Just VUnknown
    verdictOf "timeout" = Just VUnknown
    verdictOf _         = Nothing
    benignRefusal l = any (`isInfixOf` map toLower l)
        [ "model is not available", "cannot get model"
        , "unsat core is not available", "cannot get unsat core" ]

-- | Exactly one verdict, or the reason there is not one.
singleVerdict :: String -> Either String Verdict
singleVerdict out = case smtVerdicts out of
    Left bad -> Left ("solver reported an error: " ++ bad)
    Right [v] -> Right v
    Right [] -> Left "solver printed no sat/unsat/unknown verdict"
    Right vs -> Left ("solver printed " ++ show (length vs) ++ " verdicts where one was expected")

-- | Why Vampire could not use the problem, if it could not: a TPTP or SMT-LIB parse failure.
vampireFailure :: String -> Maybe String
vampireFailure out = case [ l | l <- map plain (lines out), bad l ] of
    (l : _) -> Just l
    []      -> Nothing
  where
    plain = dropWhile (`elem` ("% \t\r" :: String))
    bad l = any (`isPrefixOf` l) ["Failed with", "User error", "parse error", "Parsing Error", "Parse error"]

-- | A run that hit its time limit, phrased as an SMT "unknown" verdict so every
--   caller classifies it as Unknown (exit 2) rather than a solver failure.
timedOutOutput :: String -> String
timedOutOutput label = "unknown\n; " ++ label ++ " exceeded the solver time limit\n"

-- | Extra seconds past --solve-timeout before the child process is killed. The
--   solver's own limit normally fires first and gives a cleaner answer; the
--   wall-clock limit is the backstop that applies identically to every backend.
wallClockGraceSeconds :: Int
wallClockGraceSeconds = 2

-- | What a solver run left behind. With 'finTimedOut' the output is what the solver had
--   printed, in whole lines, before a time limit stopped it.
data Finished = Finished
    { finOutput   :: String
    , finTimedOut :: Bool
    } deriving (Show, Eq)

-- | Run a solver and give one answer: a run that hit the time limit counts as "unknown".
runBinary :: SolverOptions -> String -> FilePath -> (Int -> [String]) -> String -> IO (Either RunFailure String)
runBinary opts label exe args input = fmap answer <$> runFinished opts label exe args input
  where
    answer fin
        | finTimedOut fin = timedOutOutput label
        | otherwise       = finOutput fin

-- | Run a solver within what is left of the run. The solver is told the remaining whole
--   seconds (rounded up), and is killed 'wallClockGraceSeconds' after the exact deadline.
runFinished :: SolverOptions -> String -> FilePath -> (Int -> [String]) -> String -> IO (Either RunFailure Finished)
runFinished opts label exe args input = do
    left <- remainingSeconds opts
    if left <= 0
        then return (Right (Finished "" True))
        else do
            let limit = max 1 (ceiling left)
                killAfter = ceiling ((left + fromIntegral wallClockGraceSeconds) * 1000000)
            result <- try (capture killAfter exe (args limit) input)
            return $ case result of
                Left ex
                    | isDoesNotExistError ex ->
                        Left (NotInstalled ("Failed to execute " ++ label ++ " solver: " ++ show ex ++ "\nEnsure '" ++ exe ++ "' is installed and available in PATH."))
                    | otherwise -> Left (SolverFailed ("Failed to execute " ++ label ++ " solver: " ++ show (ex :: IOException)))
                Right (Nothing, out, _) -> Right (Finished out True)
                Right (Just code, out, err)
                    | cvc5TimedOut err -> Right (Finished out True)
                    | otherwise -> (\o -> Finished o False) <$> classifyOutput label code out err

-- | Run a process and collect its output line by line. No exit code means it was killed at the
--   time limit; the lines it had completed by then are still returned.
capture :: Int -> FilePath -> [String] -> String -> IO (Maybe ExitCode, String, String)
capture micros exe args input =
    withCreateProcess (proc exe args) { std_in = CreatePipe, std_out = CreatePipe, std_err = CreatePipe } $
        \mIn mOut mErr ph -> case (mIn, mOut, mErr) of
            (Just hIn, Just hOut, Just hErr) -> do
                outRef <- newIORef []
                errRef <- newIORef []
                outDone <- newEmptyMVar
                errDone <- newEmptyMVar
                -- A solver may exit without reading all of its input: a broken pipe is no failure.
                feeder <- forkIO (ignoreIO (hPutStr hIn input) >> ignoreIO (hClose hIn))
                outReader <- forkIO (try (collect hOut outRef) >>= putMVar outDone)
                errReader <- forkIO (try (collect hErr errRef) >>= putMVar errDone)
                code <- timeout micros (do
                            readMVar outDone >>= rethrow
                            readMVar errDone >>= rethrow
                            waitForProcess ph)
                        `finally` mapM_ killThread [feeder, outReader, errReader]
                out <- text outRef
                err <- text errRef
                return (code, out, err)
            _ -> ioError (userError "could not open pipes to the solver")
  where
    text ref = unlines . reverse <$> readIORef ref
    rethrow = either (throwIO :: IOException -> IO ()) return
    ignoreIO act = (try act :: IO (Either IOException ())) >> return ()

-- | Append each line of a handle to the list, newest first, until end of file.
collect :: Handle -> IORef [String] -> IO ()
collect h ref = do
    next <- try (hGetLine h)
    case next of
        Right l -> modifyIORef' ref (l :) >> collect h ref
        Left e | isEOFError e -> return ()
               | otherwise    -> throwIO e

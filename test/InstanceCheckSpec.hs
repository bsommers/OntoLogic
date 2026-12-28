module InstanceCheckSpec (spec) where

import Test.Hspec
import Data.List (isInfixOf, isPrefixOf)
import Data.Text (pack)
import System.Exit (ExitCode(..))
import System.Process (readProcessWithExitCode)
import Control.Monad (forM_)
import Text.Megaparsec (parse, errorBundlePretty)
import OntoLogic
import Parser (parseRegistry)
import IR.InstanceCheck
import Emitters.Python (emitPython)
import Emitters.TypeScript (emitTypeScript)
import Emitters.JsonSchema (emitJsonSchema)
import Emitters.Java (emitJava)
import Emitters.Go (emitGo)
import Emitters.Rust (emitRust)
import System.Directory (createDirectoryIfMissing, getHomeDirectory, getTemporaryDirectory, removeDirectoryRecursive)
import System.FilePath ((</>))

load :: String -> Registry
load src = either (error . errorBundlePretty) id (parse parseRegistry "t" (pack src))

-- | One class hierarchy, one axiom of each kind:
--   ax_1 field bound (already a per-field bound), ax_2 conditional with a boolean
--   field and a string, ax_3 field-vs-field, ax_4 subclass disjunction,
--   ax_5 relational (out of scope).
orders :: Registry
orders = load (unlines (orderLines ++
    [ "(def-relation placedBy Order Order)"
    , "(forall (o p) (implies (placedBy o p) (Order p)))"
    ]))

-- | The same model without the relation, so instances need no nested object.
ordersLocal :: Registry
ordersLocal = load (unlines orderLines)

orderLines :: [String]
orderLines =
    [ "(def-concept Order)"
    , "(def-concept RushOrder Order)"
    , "(def-property qty Order Integer)"
    , "(def-property status Order String)"
    , "(def-property shipped Order Boolean)"
    , "(def-property start Order Integer)"
    , "(def-property finish Order Integer)"
    , "(forall (o) (implies (Order o) (gt qty 0)))"
    , "(forall (o) (implies (and (Order o) (shipped)) (not (eq status \"draft\"))))"
    , "(forall (o) (implies (Order o) (lte start finish)))"
    , "(forall (o) (implies (RushOrder o) (or (gt qty 10) (eq status \"vip\"))))"
    ]

spec :: Spec
spec = describe "Instance-local axiom checks (IR.InstanceCheck)" $ do
    describe "classifyAxiom" $ do
        let statuses = map (classifyAxiom orders) (axioms orders)
            qty = Field "qty" PTInteger False
            status = Field "status" PTString False
        it "leaves plain numeric bounds to the per-field bounds" $
            head statuses `shouldBe` ByFieldBounds
        it "translates a conditional with a boolean field and a string comparison" $
            statuses !! 1 `shouldBe` InstanceLocal "Order"
                (CImplies (CBoolField (Field "shipped" PTBoolean False))
                          (CNot (CCompare OpEq (OField status) (OLit (LitString "draft")))))
        it "translates a field-vs-field comparison" $
            statuses !! 2 `shouldBe` InstanceLocal "Order"
                (CCompare OpLte (OField (Field "start" PTInteger False)) (OField (Field "finish" PTInteger False)))
        it "attaches a subclass axiom to the subclass, using inherited fields" $
            statuses !! 3 `shouldBe` InstanceLocal "RushOrder"
                (COr (CCompare OpGt (OField qty) (OLit (LitInt 10)))
                     (CCompare OpEq (OField status) (OLit (LitString "vip"))))
        it "does not enforce a relational axiom and says why" $
            case statuses !! 4 of
                Unmapped r -> r `shouldContain` "does not constrain one instance"
                other -> expectationFailure (show other)
        it "rejects ordering on a String field, a field of another class, and a collection field" $ do
            let reg = load $ unlines
                    [ "(def-concept A) (def-concept B)"
                    , "(def-property s A String) (def-property b B Integer)"
                    , "(def-property o A Integer :cardinality 0..*)"
                    , "(forall (x) (implies (A x) (gt s 1)))"
                    , "(forall (x) (implies (A x) (eq b 1)))"
                    , "(forall (x) (implies (A x) (eq o 1)))"
                    ]
                reasons = [ r | Unmapped r <- map (classifyAxiom reg) (axioms reg) ]
            map (take 30) reasons `shouldBe`
                [ "ordering comparison on non-num", "field b is not declared on A o", "field o is a collection; the s" ]
        it "names axioms ax_N in registry order, as the solver does" $ do
            let plan = planAxioms orders
            map checkName (planChecks plan) `shouldBe` ["ax_2", "ax_3", "ax_4"]
            map neName (planNotEnforced plan) `shouldBe` ["ax_5"]

    describe "optional fields (enforced since 1.8.4)" $ do
        let reg = load $ unlines
                [ "(def-concept A)"
                , "(def-property o A Integer :optional True)"
                , "(def-property m A String :optional True)"
                , "(def-property k A Integer)"
                , "(forall (x) (implies (and (A x) (eq m \"auto\")) (or (gt o 5) (gt k 5))))"
                , "(forall (x) (implies (A x) (ne m \"off\")))"
                ]
            o = Field "o" PTInteger True
            m = Field "m" PTString True
            k = Field "k" PTInteger False
        it "guards each comparison by the presence of the field" $
            map (classifyAxiom reg) (axioms reg) `shouldBe`
                [ InstanceLocal "A" (CImplies
                    (CAnd (CPresent m) (CCompare OpEq (OField m) (OLit (LitString "auto"))))
                    (COr (CAnd (CPresent o) (CCompare OpGt (OField o) (OLit (LitInt 5))))
                         (CCompare OpGt (OField k) (OLit (LitInt 5)))))
                , InstanceLocal "A" (COr (CNot (CPresent m)) (CCompare OpNe (OField m) (OLit (LitString "off"))))
                ]
        it "Python: absent and present values are checked at runtime" $ do
            let script = unlines
                    [ "from pydantic import ValidationError"
                    , "def ok(**kw):"
                    , "    try:"
                    , "        A(**kw)"
                    , "        return True"
                    , "    except ValidationError:"
                    , "        return False"
                    , "assert ok(k=1)"
                    , "assert ok(k=1, m='auto', o=6)"
                    , "assert ok(k=9, m='auto')"
                    , "assert not ok(k=1, m='auto')"
                    , "assert not ok(k=1, m='auto', o=5)"
                    , "assert not ok(k=9, m='off')"
                    ]
            res <- readProcessWithExitCode "python3" ["-c", emitPython reg ++ "\n" ++ script] ""
            res `shouldBe` (ExitSuccess, "", "")
        it "Go: compiles and checks pointers only when set" $ withTool "go" $ \dir -> do
            let models = unlines (map (\l -> if l == "package models" then "package main" else l) (lines (emitGo reg)))
                src = unlines
                    [ "package main"
                    , "import \"os\""
                    , "func check(ok bool, what string) { if !ok { println(what); os.Exit(1) } }"
                    , "func main() {"
                    , "  auto := \"auto\"; off := \"off\"; six := int64(6); five := int64(5)"
                    , "  a := A{K: 1}; check(len(a.Validate()) == 0, \"absent\")"
                    , "  a = A{K: 1, M: &auto, O: &six}; check(len(a.Validate()) == 0, \"six\")"
                    , "  a = A{K: 1, M: &auto}; check(len(a.Validate()) == 1, \"auto, no o\")"
                    , "  a = A{K: 1, M: &auto, O: &five}; check(len(a.Validate()) == 1, \"five\")"
                    , "  a = A{K: 9, M: &off}; check(len(a.Validate()) == 1, \"off\")"
                    , "}"
                    ]
            writeFile (dir </> "models.go") models
            writeFile (dir </> "main.go") src
            res <- readProcessWithExitCode "go" ["run", dir </> "models.go", dir </> "main.go"] ""
            res `shouldBe` (ExitSuccess, "", "")
        it "Rust: compiles and checks Options only when set" $ withTool "rustc" $ \dir -> do
            let src = unlines
                    [ "fn a(k: i64, m: Option<&str>, o: Option<i64>) -> A { A { k, m: m.map(|s| s.to_string()), o } }"
                    , "fn main() {"
                    , "    assert!(a(1, None, None).validate().is_ok());"
                    , "    assert!(a(1, Some(\"auto\"), Some(6)).validate().is_ok());"
                    , "    assert!(a(1, Some(\"auto\"), None).validate().is_err());"
                    , "    assert!(a(1, Some(\"auto\"), Some(5)).validate().is_err());"
                    , "    assert!(a(9, Some(\"off\"), None).validate().is_err());"
                    , "}"
                    ]
            writeFile (dir </> "main.rs") (emitRust reg ++ "\n" ++ src)
            (c1, _, e1) <- readProcessWithExitCode "rustc" ["--edition", "2021", "-A", "dead_code", dir </> "main.rs", "-o", dir </> "main"] ""
            (c1, e1) `shouldBe` (ExitSuccess, "")
            res <- readProcessWithExitCode (dir </> "main") [] ""
            res `shouldBe` (ExitSuccess, "", "")
        it "TypeScript, Java and JSON Schema test presence first" $ do
            emitTypeScript reg `shouldContain` "((data.o !== undefined) && (data.o > 5))"
            concatMap snd (emitJava reg) `shouldContain` "((getO() != null) && (getO().doubleValue() > 5))"
            emitJsonSchema reg `shouldContain` "{ \"allOf\": [{ \"required\": [\"o\"] }, { \"properties\": { \"o\": { \"exclusiveMinimum\": 5 } } }] }"

    describe "Python emitter" $ do
        let code = emitPython orders
        it "emits one model_validator per enforced axiom" $ do
            code `shouldContain` "    @model_validator(mode=\"after\")\n    def check_ax_3(self):\n"
            code `shouldContain` "        if not (self.start <= self.finish):\n            raise ValueError(\"axiom ax_3 violated: "
            code `shouldContain` "        if not ((not (self.shipped is True)) or (not (self.status == \"draft\"))):\n"
            code `shouldContain` "class RushOrder(Order):\n\n    @model_validator(mode=\"after\")\n    def check_ax_4(self):\n"
        it "lists the out-of-scope axiom as a comment with its reason" $ do
            code `shouldContain` ("# " ++ notEnforcedHeader)
            code `shouldContain` "#   ax_5 (not of the form (forall (x) (implies (C x) ...)); it does not constrain one instance of one class):"
        it "rejects violating instances and accepts valid ones at runtime" $ do
            let script = unlines
                    [ "import sys"
                    , "from pydantic import ValidationError"
                    , "def rejects(cls, **kw):"
                    , "    try:"
                    , "        cls(**kw)"
                    , "    except ValidationError:"
                    , "        return True"
                    , "    return False"
                    , "ok = dict(qty=5, status='open', shipped=True, start=1, finish=2)"
                    , "O = Order"
                    , "O(**ok)"
                    , "assert rejects(O, **dict(ok, start=3)), 'ax_3: start > finish must fail'"
                    , "assert rejects(O, **dict(ok, status='draft')), 'ax_2: shipped draft must fail'"
                    , "O(**dict(ok, status='draft', shipped=False))"
                    , "R = RushOrder"
                    , "R(**dict(ok, qty=11))"
                    , "R(**dict(ok, status='vip'))"
                    , "assert rejects(R, **dict(ok, qty=5)), 'ax_4: rush order needs qty > 10 or vip'"
                    , "assert rejects(R, **dict(ok, qty=11, start=9)), 'ax_3 is inherited'"
                    ]
            (exitCode, out, err) <- readProcessWithExitCode "python3" ["-c", emitPython ordersLocal ++ "\n" ++ script] ""
            (exitCode, out, err) `shouldBe` (ExitSuccess, "", "")

    describe "TypeScript emitter" $ do
        let code = emitTypeScript orders
        it "refines the schema with each enforced axiom, ancestors' included" $ do
            code `shouldContain` "export const OrderObjectSchema = z.object({"
            code `shouldContain` "export const RushOrderObjectSchema = OrderObjectSchema.extend({"
            code `shouldContain` "  .refine((data) => (data.start <= data.finish), { message: \"axiom ax_3 violated: "
            code `shouldContain` "  .refine((data) => ((data.qty > 10) || (data.status === \"vip\")), { message: \"axiom ax_4 violated: "
            length (filter ("ax_3 violated" `isInfixOf`) (lines code)) `shouldBe` 2
        it "lists the out-of-scope axiom as a comment with its reason" $
            code `shouldContain` "//   ax_5 (not of the form"
        it "evaluates the refinement predicates as the solver would" $ do
            -- Without zod at hand, run the emitted predicates directly in node.
            let preds = [ drop (length "  .refine(") (takeWhile (/= '{') l)
                        | l <- lines code, "  .refine((data) => " `isPrefixOf` l ]
                js = unlines $
                    [ "const preds = [" ] ++ [ "  " ++ reverse (dropWhile (`elem` ", ") (reverse p)) ++ "," | p <- preds ] ++
                    [ "];"
                    , "const ok = { qty: 11, status: 'open', shipped: true, start: 1, finish: 2 };"
                    , "const all = (d) => preds.every((p) => p(d));"
                    , "if (!all(ok)) process.exit(2);"
                    , "if (all({ ...ok, start: 3 })) process.exit(3);"
                    , "if (all({ ...ok, status: 'draft' })) process.exit(4);"
                    , "if (all({ ...ok, qty: 5 })) process.exit(5);"
                    ]
            (have, _, _) <- readProcessWithExitCode "node" ["--version"] ""
            if have /= ExitSuccess
                then pendingWith "node not installed"
                else do
                    (exitCode, _, err) <- readProcessWithExitCode "node" ["-e", js] ""
                    (exitCode, err) `shouldBe` (ExitSuccess, "")

    describe "JSON Schema emitter" $ do
        let schema = emitJsonSchema orders
        it "expresses an enforced axiom with if/then and not" $
            schema `shouldContain` "{ \"$comment\": \"ax_2: forall o (Order(o) and shipped() implies not status = draft)\", \"allOf\": [{ \"if\": { \"properties\": { \"shipped\": { \"const\": true } } }, \"then\": { \"not\": { \"properties\": { \"status\": { \"const\": \"draft\" } } } } }] }"
        it "expresses a disjunction with anyOf on the subclass" $
            schema `shouldContain` "\"allOf\": [{ \"anyOf\": [{ \"properties\": { \"qty\": { \"exclusiveMinimum\": 10 } } }, { \"properties\": { \"status\": { \"const\": \"vip\" } } }] }]"
        it "keeps field-vs-field and relational axioms in the root $comment with reasons" $ do
            schema `shouldContain` "ax_3 (compares two fields, which JSON Schema cannot express)"
            schema `shouldContain` "ax_5 (not of the form"
        it "is valid JSON" $ do
            (exitCode, _, err) <- readProcessWithExitCode "python3" ["-c", "import json, sys; json.loads(sys.stdin.read())"] schema
            (exitCode, err) `shouldBe` (ExitSuccess, "")
        it "rejects violating instances with a JSON Schema validator" $ do
            (have, _, _) <- readProcessWithExitCode "python3" ["-c", "import jsonschema"] ""
            if have /= ExitSuccess
                then pendingWith "python jsonschema not installed"
                else do
                    let script = unlines
                            [ "import json, sys, jsonschema"
                            , "s = json.loads(sys.stdin.read())"
                            , "def valid(name, inst):"
                            , "    sub = dict(s, **{'$ref': '#/$defs/' + name})"
                            , "    return jsonschema.Draft202012Validator(sub).is_valid(inst)"
                            , "ok = dict(qty=11, status='open', shipped=True, start=1, finish=2)"
                            , "assert valid('RushOrder', ok)"
                            , "assert not valid('Order', dict(ok, status='draft'))"
                            , "assert not valid('RushOrder', dict(ok, qty=5))"
                            ]
                    (exitCode, _, err) <- readProcessWithExitCode "python3" ["-c", script] (emitJsonSchema ordersLocal)
                    (exitCode, err) `shouldBe` (ExitSuccess, "")

    describe "Java emitter" $ do
        let files = emitJava orders
            classFile n = maybe "" id (lookup n files)
        it "emits an @AssertTrue method per enforced axiom, null-safe through getters" $ do
            classFile "Order" `shouldContain` "    @AssertTrue(message = \"axiom ax_3 violated: "
            classFile "Order" `shouldContain` "    public boolean isAx_3Satisfied() {\n        if (getStart() == null || getFinish() == null) {\n            return true;\n        }\n        return (getStart().doubleValue() <= getFinish().doubleValue());\n"
            classFile "RushOrder" `shouldContain` "return ((getQty().doubleValue() > 10) || Objects.equals(getStatus(), \"vip\"));"
        it "compiles, and the checks reject violating instances" $
            withTool "javac" $ \dir -> do
                home <- getHomeDirectory
                (_, jarOut, _) <- readProcessWithExitCode "find" [home </> ".gradle" </> "caches", "-name", "jakarta.validation-api-*.jar"] ""
                case lines jarOut of
                    [] -> pendingWith "jakarta.validation-api jar not found"
                    (jar : _) -> do
                        let local = emitJava ordersLocal
                            mainSrc = unlines
                                [ "package ontologic.generated;"
                                , "public class Main {"
                                , "  static <T extends Order> T fill(T o, int qty, String status, boolean shipped, int start, int finish) {"
                                , "    o.setQty(qty); o.setStatus(status); o.setShipped(shipped); o.setStart(start); o.setFinish(finish); return o;"
                                , "  }"
                                , "  static void check(boolean ok, String what) { if (!ok) { System.err.println(what); System.exit(1); } }"
                                , "  public static void main(String[] a) {"
                                , "    check(fill(new Order(), 5, \"open\", true, 1, 2).isAx_3Satisfied(), \"valid order\");"
                                , "    check(!fill(new Order(), 5, \"open\", true, 3, 2).isAx_3Satisfied(), \"ax_3\");"
                                , "    check(!fill(new Order(), 5, \"draft\", true, 1, 2).isAx_2Satisfied(), \"ax_2\");"
                                , "    check(fill(new Order(), 5, \"draft\", false, 1, 2).isAx_2Satisfied(), \"ax_2 premise false\");"
                                , "    check(!fill(new RushOrder(), 5, \"open\", true, 1, 2).isAx_4Satisfied(), \"ax_4\");"
                                , "    check(fill(new RushOrder(), 5, \"vip\", true, 1, 2).isAx_4Satisfied(), \"ax_4 vip\");"
                                , "    check(!fill(new RushOrder(), 11, \"open\", true, 3, 2).isAx_3Satisfied(), \"ax_3 inherited\");"
                                , "  }"
                                , "}"
                                ]
                            srcs = [ dir </> (n ++ ".java") | (n, _) <- local ] ++ [dir </> "Main.java"]
                        forM_ local $ \(n, code) -> writeFile (dir </> (n ++ ".java")) code
                        writeFile (dir </> "Main.java") mainSrc
                        (c1, _, e1) <- readProcessWithExitCode "javac" (["-cp", jar, "-d", dir] ++ srcs) ""
                        (c1, e1) `shouldBe` (ExitSuccess, "")
                        (c2, _, e2) <- readProcessWithExitCode "java" ["-cp", dir ++ ":" ++ jar, "ontologic.generated.Main"] ""
                        (c2, e2) `shouldBe` (ExitSuccess, "")

    describe "Go emitter" $ do
        let code = emitGo orders
        it "adds each enforced axiom to Validate()" $ do
            code `shouldContain` "    // ax_3: forall o (Order(o) implies lte(start, finish))\n    if !(m.Start <= m.Finish) {\n        allErrors = append(allErrors, \"axiom ax_3 violated: "
            code `shouldContain` "    if !((m.Qty > 10) || (m.Status == \"vip\")) {"
            code `shouldContain` "//   ax_5 (not of the form"
        it "builds, and Validate() rejects violating instances" $
            withTool "go" $ \dir -> do
                let src = unlines
                        [ "package main"
                        , "import \"os\""
                        , "func check(ok bool, what string) { if !ok { println(what); os.Exit(1) } }"
                        , "func main() {"
                        , "  o := func(q int64, s string, sh bool, a, b int64) Order { return Order{Qty: q, Status: s, Shipped: sh, Start: a, Finish: b} }"
                        , "  v := o(5, \"open\", true, 1, 2); check(len(v.Validate()) == 0, \"valid order\")"
                        , "  v = o(5, \"open\", true, 3, 2); check(len(v.Validate()) == 1, \"ax_3\")"
                        , "  v = o(5, \"draft\", true, 1, 2); check(len(v.Validate()) == 1, \"ax_2\")"
                        , "  r := RushOrder{Order: o(5, \"open\", true, 1, 2)}; check(len(r.Validate()) == 1, \"ax_4\")"
                        , "  r = RushOrder{Order: o(5, \"vip\", true, 3, 2)}; check(len(r.Validate()) == 1, \"ax_3 inherited\")"
                        , "}"
                        ]
                    models = unlines (map (\l -> if l == "package models" then "package main" else l) (lines (emitGo ordersLocal)))
                writeFile (dir </> "models.go") models
                writeFile (dir </> "main.go") src
                (c, out, err) <- readProcessWithExitCode "go" ["run", dir </> "models.go", dir </> "main.go"] ""
                (c, out, err) `shouldBe` (ExitSuccess, "", "")

    describe "Rust emitter" $ do
        let code = emitRust orders
        it "adds each enforced axiom to validate(), reaching inherited fields through base" $ do
            code `shouldContain` "        if !(self.start <= self.finish) {\n            errors.push(\"axiom ax_3 violated: "
            code `shouldContain` "        if !((self.base.qty > 10) || (self.base.status == \"vip\")) {"
            code `shouldContain` "//   ax_5 (not of the form"
        it "compiles, and validate() rejects violating instances" $
            withTool "rustc" $ \dir -> do
                let src = unlines
                        [ "fn order(qty: i64, status: &str, shipped: bool, start: i64, finish: i64) -> Order {"
                        , "    Order { qty, status: status.to_string(), shipped, start, finish }"
                        , "}"
                        , "fn main() {"
                        , "    assert!(order(5, \"open\", true, 1, 2).validate().is_ok());"
                        , "    assert!(order(5, \"open\", true, 3, 2).validate().is_err());"
                        , "    assert!(order(5, \"draft\", true, 1, 2).validate().is_err());"
                        , "    assert!(order(5, \"draft\", false, 1, 2).validate().is_ok());"
                        , "    assert!(RushOrder { base: order(11, \"open\", true, 1, 2) }.validate().is_ok());"
                        , "    assert!(RushOrder { base: order(5, \"vip\", true, 1, 2) }.validate().is_ok());"
                        , "    assert!(RushOrder { base: order(5, \"open\", true, 1, 2) }.validate().is_err());"
                        , "    assert!(RushOrder { base: order(11, \"open\", true, 3, 2) }.validate().is_err());"
                        , "}"
                        ]
                writeFile (dir </> "main.rs") (emitRust ordersLocal ++ "\n" ++ src)
                (c1, _, e1) <- readProcessWithExitCode "rustc" ["--edition", "2021", "-A", "dead_code", dir </> "main.rs", "-o", dir </> "main"] ""
                (c1, e1) `shouldBe` (ExitSuccess, "")
                (c2, _, e2) <- readProcessWithExitCode (dir </> "main") [] ""
                (c2, e2) `shouldBe` (ExitSuccess, "")

-- | Run an action in a fresh scratch directory when the tool is installed;
--   otherwise mark the example pending.
withTool :: String -> (FilePath -> IO ()) -> IO ()
withTool tool act = do
    (found, _, _) <- readProcessWithExitCode "sh" ["-c", "command -v " ++ tool] ""
    if found /= ExitSuccess
        then pendingWith (tool ++ " not installed")
        else do
            tmp <- getTemporaryDirectory
            let dir = tmp </> ("ontologic-instancecheck-" ++ tool)
            createDirectoryIfMissing True dir
            act dir
            removeDirectoryRecursive dir

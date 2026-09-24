{-# LANGUAGE OverloadedStrings #-}
module Parser where

import Text.Megaparsec
import Text.Megaparsec.Char
import qualified Text.Megaparsec.Char.Lexer as L
import Data.Text (Text)
import Data.Void
import Control.Monad (when)
import Data.List (isPrefixOf)
import OntoLogic

type Parser = Parsec Void Text

sc :: Parser ()
sc = L.space space1 (L.skipLineComment ";") empty

lexeme :: Parser a -> Parser a
lexeme = L.lexeme sc

symbol :: Text -> Parser Text
symbol = L.symbol sc

identChar :: Parser Char
identChar = alphaNumChar <|> char '_' <|> char ':' <|> char '-'

-- | A reserved word that is not the prefix of a longer identifier.
keyword :: Text -> Parser Text
keyword w = lexeme (try (string w <* notFollowedBy identChar))

parens :: Parser a -> Parser a
parens = between (symbol "(") (symbol ")")

-- | Main Parser Entry
parseRegistry :: Parser Registry
parseRegistry = do
    sc
    items <- many parseItem
    eof
    return $ foldr addItem emptyRegistry items

data Item = IConcept Name (Maybe Name)
          | IProperty Property
          | IRelation Relation
          | IImport ImportDecl
          | INamespace NamespaceDecl
          | IAxiom FOL

parseItem :: Parser Item
parseItem = parens (
        parseDefConcept <|>
        parseDefProperty <|>
        parseDefRelation <|>
        parseImport <|>
        parseNamespace <|>
        parseDefAxiom <|>
        (IAxiom <$> parseFOL)
    )

parseDefAxiom :: Parser Item
parseDefAxiom = do
    _ <- keyword "def-axiom"
    _ <- optional (try stringLiteral)
    fol <- parens parseFOL <|> parseFOL
    return $ IAxiom fol

parseImport :: Parser Item
parseImport = do
    _ <- keyword "import"
    path <- stringLiteral
    return $ IImport (ImportDecl path)

parseNamespace :: Parser Item
parseNamespace = do
    _ <- keyword "namespace"
    prefix <- identifier
    uri <- optional (try stringLiteral <|> identifier)
    return $ INamespace (NamespaceDecl prefix uri)

parseDefConcept :: Parser Item
parseDefConcept = do
    _ <- keyword "def-concept"
    name <- identifier
    parent <- optional identifier
    return $ IConcept name parent

parseDefProperty :: Parser Item
parseDefProperty = do
    _ <- keyword "def-property"
    name <- identifier
    dom <- identifier
    rngStr <- identifier
    let rng = parsePropertyType rngStr
    return $ IProperty (Property name dom rng)

parseDefRelation :: Parser Item
parseDefRelation = do
    _ <- keyword "def-relation"
    name <- identifier
    dom <- identifier
    rng <- identifier
    return $ IRelation (Relation name dom rng)

parseFOL :: Parser FOL
parseFOL = 
    parseForAll <|>
    parseExists <|>
    parseImplies <|>
    parseIff <|>
    parseAnd <|>
    parseOr <|>
    parseNot <|>
    parsePredicate

parseForAll :: Parser FOL
parseForAll = do
    _ <- keyword "forall"
    vars <- parens (some identifier)
    body <- parens parseFOL
    return $ foldr ForAll body vars

parseExists :: Parser FOL
parseExists = do
    _ <- keyword "exists"
    vars <- parens (some identifier)
    body <- parens parseFOL
    return $ foldr Exists body vars

parseImplies :: Parser FOL
parseImplies = do
    _ <- keyword "implies"
    p <- parens parseFOL
    q <- parens parseFOL
    return $ Implies p q

parseIff :: Parser FOL
parseIff = do
    _ <- keyword "iff"
    p <- parens parseFOL
    q <- parens parseFOL
    return $ Iff p q

parseAnd :: Parser FOL
parseAnd = do
    _ <- keyword "and"
    p <- parens parseFOL
    q <- parens parseFOL
    return $ And p q

parseOr :: Parser FOL
parseOr = do
    _ <- keyword "or"
    p <- parens parseFOL
    q <- parens parseFOL
    return $ Or p q

parseNot :: Parser FOL
parseNot = do
    _ <- keyword "not"
    p <- parens parseFOL
    return $ Not p

reservedWords :: [String]
reservedWords = ["forall", "exists", "implies", "iff", "and", "or", "not", "import", "namespace"]

parsePredicate :: Parser FOL
parsePredicate = do
    o <- getOffset
    op <- identifier
    when ("def-" `isPrefixOf` op || op `elem` reservedWords) $ do
        setOffset o
        fail ("unknown form '" ++ op ++ "'")
    args <- many parseTerm
    return $ Predicate op args

parseTerm :: Parser Term
parseTerm = (Constant <$> try stringLiteral) 
        <|> (try (Constant . show <$> (L.signed sc L.float :: Parser Double)))
        <|> (try (Constant . show <$> (L.signed sc L.decimal :: Parser Integer)))
        <|> (try (keyword "True" >> pure (Constant "True")))
        <|> (try (keyword "False" >> pure (Constant "False")))
        <|> (try (keyword "true" >> pure (Constant "True")))
        <|> (try (keyword "false" >> pure (Constant "False")))
        <|> (Var <$> identifier)

identifier :: Parser String
identifier = lexeme ((:) <$> (letterChar <|> char '_') <*> many identChar)

stringLiteral :: Parser String
stringLiteral = lexeme (char '"' >> manyTill L.charLiteral (char '"'))

addItem :: Item -> Registry -> Registry
addItem (IConcept n p) r = r { concepts = (n, p) : concepts r }
addItem (IProperty p) r  = r { properties = p : properties r }
addItem (IRelation rel) r = r { relations = rel : relations r }
addItem (IImport imp) r   = r { imports = imp : imports r }
addItem (INamespace ns) r = r { namespaces = ns : namespaces r }
addItem (IAxiom a) r     = r { axioms = a : axioms r }

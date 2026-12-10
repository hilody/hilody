/// SQL twin of `sectionRankOf`: 1 when [col] starts with `a`-`z`, else 0
/// (NULL gives 0 too; callers that need NULL last put `col IS NULL` first).
/// [col] is always a fixed column expression written in code, never user
/// text. Columns are already folded and lower-cased and compare BINARY, so
/// the range test is exact.
String sectionRankSql(String col) =>
    "(CASE WHEN substr($col,1,1) BETWEEN 'a' AND 'z' THEN 1 ELSE 0 END)";

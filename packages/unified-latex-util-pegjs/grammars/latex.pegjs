{
    function toString(e) {
        if (typeof e === "string") {
            return e;
        }
        if (typeof e.content === "string") {
            return e.content;
        }
        if (e && e.type === "whitespace") {
            return " ";
        }
        return e;
    }

    function compare_env(g1, g2) {
        const g1Name =
            typeof g1 === "string" ? g1 : g1.content.map(toString).join("");
        const g2Name =
            typeof g2 === "string" ? g2 : g2.content.map(toString).join("");
        return g1Name === g2Name;
    }

    function createNode(type, extra = {}) {
        return { type, ...extra, position: location() };
    }

    // In math mode, whitespace next to groups, `&`, `^` and `_` is not significant. It is kept
    // (so that it isn't lost if the content turns out to be in text mode, e.g. the argument
    // of an unknown macro) but marked so that it can be removed once the content is known
    // to be in math mode.
    function markDroppableInMath(before, x, after) {
        const mark = (ws) => ({ ...ws, _renderInfo: { droppableInMath: true } });
        return [...before.map(mark), x, ...after.map(mark)];
    }
}

document "document"
    = content:token* {
            return createNode("root", { content: content.flatMap((x) => x) });
        }

// This rule is used as the entry rule to parse when you know that the string only contains math
math "math" = x:math_token* { return x.flatMap((x) => x); }

token "token"
    = href_macro
    / special_macro
    / macro
    / full_comment
    / group
    / math_shift eq:(!math_shift t:math_token { return t; })+ math_shift {
            return createNode("inlinemath", { content: eq.flatMap((x) => x) });
        }
    / alignment_tab
    / parbreak
    / macro_parameter
    / ignore
    / number
    / whitespace
    / punctuation
    / s:$(!nonchar_token .)+ { return createNode("string", { content: s }); }
    // If all else fails, we allow special tokens. If one of these
    // is matched, it means there is an unbalanced group.
    / begin_group
    / end_group
    / math_shift
    / s:. { return createNode("string", { content: s }); }

parbreak "parbreak"
    = (
        // Comments eat the whitespace in front of them, so if a
        // parbreak is follwed by a comment, we don't want to eat that
        // whitespace.
        sp* nl (sp* nl)+ sp* !comment_start
        / sp* nl (sp* nl)+
    ) { return createNode("parbreak"); }

math_token "math token"
    = math_href_macro
    / special_macro
    / macro
    / full_comment
    // Groups inherit math mode. Macros whose arguments are in text mode (e.g. `\text{...}`)
    // have their arguments reparsed after their arguments are attached.
    / l:whitespace* x:math_group r:whitespace* {
            return markDroppableInMath(l, x, r);
        }
    / l:whitespace* x:alignment_tab r:whitespace* {
            return markDroppableInMath(l, x, r);
        }
    / macro_parameter
    // The position of `^` and `_` doesn't include the whitespace around them
    / l:whitespace*
        x:(
            superscript {
                return createNode("macro", { content: "^", escapeToken: "" });
            }
        )
        r:whitespace* { return markDroppableInMath(l, x, r); }
    / l:whitespace*
        x:(
            subscript {
                return createNode("macro", { content: "_", escapeToken: "" });
            }
        )
        r:whitespace* { return markDroppableInMath(l, x, r); }
    / ignore
    / whitespace
    / s:. { return createNode("string", { content: s }); }

nonchar_token "nonchar token"
    = escape
    / "%"
    / begin_group
    / end_group
    / math_shift
    / alignment_tab
    / nl
    / macro_parameter
    / ignore
    / sp
    / punctuation
    / EOF

whitespace "whitespace"
    = (nl sp* / sp+ nl !comment_start sp* !nl / sp+) {
            return createNode("whitespace");
        }

number "number"
    = s:(
        a:num+ "." b:num+ { return a.join("") + "." + b.join(""); }
        / "." b:num+ { return "." + b.join(""); }
        / a:num+ "." { return a.join("") + "."; }
    ) { return createNode("string", { content: s }); }

special_macro "special macro" // for the special macros like \[ \] and \begin{} \end{} etc.
    // \verb|xxx| and \verb*|xxx|
    = escape
        env:("verb*" / "verb")
        e:.
        x:(!(end:. & { return end == e; }) x:. { return x; })*
        (end:. & { return end == e; }) {
            return createNode("verb", {
                env: env,
                escape: e,
                content: x.join(""),
            });
        }
    // verbatim macro in listings package
    / verbatim_listings
    // verbatim macro in minted package
    / verbatim_minted
    // url macros
    / url_macro
    // verbatim environment
    / verbatim_minted_environment
    / verbatim_environment_with_optional_arg
    / verbatim_environment
    // display math with \[...\]
    / begin_display_math
        x:(!end_display_math x:math_token { return x; })*
        end_display_math {
            return createNode("displaymath", { content: x.flatMap((x) => x) });
        }
    // inline math with \(...\)
    / begin_inline_math
        x:(!end_inline_math x:math_token { return x; })*
        end_inline_math {
            return createNode("inlinemath", { content: x.flatMap((x) => x) });
        }
    // display math with $$...$$
    / math_shift
        math_shift
        x:(!(math_shift math_shift) x:math_token { return x; })*
        math_shift
        math_shift {
            return createNode("displaymath", { content: x.flatMap((x) => x) });
        }
    // math with $...$
    / math_environment
    / environment

square_bracket_argument
    = "["
        o:(
            !(
                    end:token
                        & {
                                return (
                                    end.type === "string" && end.content === "]"
                                );
                            }
                )
                x:token { return x; }
        )*
        "]" {
            return [
                createNode("string", { content: "[" }),
                ...o,
                createNode("string", { content: "]" }),
            ];
        }

verbatim_group
    = begin_group v:(!end_group x:. { return x; })* end_group {
            return createNode("group", {
                content: createNode("string", { content: v.join("") }),
            });
        }

verbatim_delimited_by_char
    = d:[^ \t\n\r]
        v:(!(end:. & { return end == d; }) x:. { return x; })*
        (end:. & { return end == d; }) {
            return [
                createNode("string", { content: d }),
                createNode("string", { content: v.join("") }),
                createNode("string", { content: d }),
            ];
        }

verbatim_listings "verbatim listings"
    = escape
        macro:"lstinline"
        option:square_bracket_argument?
        verbatim:(verbatim_group / verbatim_delimited_by_char) {
            return [
                createNode("macro", { content: macro }),
                ...(option || []),
                ...[].concat(verbatim),
            ];
        }

verbatim_minted "verbatim minted"
    = escape
        macro:("mintinline" / "mint")
        option:square_bracket_argument?
        language:group
        verbatim:(verbatim_group / verbatim_delimited_by_char) {
            return [
                createNode("macro", { content: macro }),
                ...(option || []),
                language,
                ...[].concat(verbatim),
            ];
        }

url_macro "url macro"
    = escape
        macro:("url" / "nolinkurl" / "hyperbaseurl")
        !char
        sp_nl*
        arg:raw_url_group {
            return createNode("macro", {
                content: macro,
                args: [arg],
            });
        }

href_macro "href macro"
    = args:href_arguments text:normal_arg {
            return createNode("macro", { content: "href", args: [...args, text] });
        }

math_href_macro "math href macro"
    = args:href_arguments g:math_group {
            const text = {
                type: "argument",
                openMark: "{",
                closeMark: "}",
                content: g.content,
                position: g.position,
            };
            return createNode("macro", { content: "href", args: [...args, text] });
        }

href_arguments
    = escape
        "href"
        !char
        sp_nl*
        opt:optional_arg?
        sp_nl*
        url:raw_url_group
        sp_nl* {
            return [
                opt || {
                    type: "argument",
                    openMark: "",
                    closeMark: "",
                    content: [],
                },
                url,
            ];
        }

raw_url_group "raw url group"
    = begin_group chars:raw_url_group_char* end_group {
        return createNode("argument", {
            openMark: "{",
            closeMark: "}",
            content: [createNode("string", { content: chars.join("") })],
        });
    }

raw_url_group_char
    = begin_group c:raw_url_group_char* end_group {
        return "{" + c.join("") + "}";
    }
    / !end_group x:. {
        return x;
    }

optional_arg "optional argument"
    = "["
        o:(
            !(
                    end:token
                        & {
                                return (
                                    end.type === "string" && end.content === "]"
                                );
                            }
                )
                x:token { return x; }
        )*
        "]" {
            return createNode("argument", {
                openMark: "[",
                closeMark: "]",
                content: o.flatMap((x) => x),
            });
        }

normal_arg "normal argument"
    = g:group {
        return createNode("argument", {
            openMark: "{",
            closeMark: "}",
            content: g.content,
        });
    }

sp_nl = sp / nl

verbatim_minted_environment "verbatim minted environment"
    = begin_env
        begin_group
        env:"minted"
        end_group
        option:square_bracket_argument?
        language:group
        body:$(
            !(
                    end_env
                        end_env:group
                        & { return compare_env({ content: [env] }, end_env); }
                )
                .
        )*
        end_env
        begin_group
        "minted"
        end_group {
            const content = [
                ...(option || []),
                language,
                { type: "string", content: body },
            ];
            return createNode("environment", {
                env,
                content,
            });
        }

verbatim_environment_with_optional_arg "verbatim environment with optional arg"
    = begin_env
        begin_group
        env:verbatim_env_name_allows_optional_arg
        end_group
        option:square_bracket_argument?
        body:$(
            !(
                    end_env
                        end_env:group
                        & { return compare_env({ content: [env] }, end_env); }
                )
                x:. { return x; }
        )*
        end_env
        begin_group
        verbatim_env_name_allows_optional_arg
        end_group {
            const content = option ? [...option, { type: "string", content: body }] : [{ type: "string", content: body }];
            return createNode("environment", {
                env,
                content,
            });
        }

verbatim_environment "verbatim environment"
    = begin_env
        begin_group
        env:verbatim_env_name
        end_group
        body:$(
            !(
                    end_env
                        end_env:group
                        & { return compare_env({ content: [env] }, end_env); }
                )
                x:. { return x; }
        )*
        end_env
        begin_group
        verbatim_env_name
        end_group {
            return createNode("verbatim", {
                env,
                content: body,
            });
        }

verbatim_env_name
    // standard verbatim environments. `verbatim*` must be listed first
    = "verbatim*"
    / "verbatim"
    / "filecontents*"
    / "filecontents"
    // comment environment provided by \usepackage{verbatim}
    / "comment"

// Names of verbatim environments that allow optional arguments.
// For example
// \begin{lstlisting}[language=Python]
// XXX
// \end{lstlisting}
// The `[language=Python]` part should not be parsed as part of the verbatim content.
verbatim_env_name_allows_optional_arg
    // lstlisting environment provided by \usepackage{listings}.
    = "lstlisting"

macro "macro"
    = m:(escape n:char+ { return n.join(""); } / escape n:. { return n; }) {
            return createNode("macro", { content: m });
        }

group "group"
    = begin_group x:(!end_group c:token { return c; })* end_group {
            return createNode("group", { content: x.flatMap((x) => x) });
        }

// Match a group but return its contents as a raw string.
// This is used for environment matching
group_contents_as_string = g:group { return text().slice(1, -1); }

environment "environment"
    = begin_env
        env:group_contents_as_string
        env_comment:sameline_comment?
        body:(
            !(
                    end_env
                        end_env:group_contents_as_string
                        & { return compare_env(env, end_env); }
                )
                x:token { return x; }
        )*
        end_env
        group_contents_as_string {
            body = body.flatMap((x) => x);
            return createNode("environment", {
                env,
                content: env_comment ? [env_comment, ...body] : body,
            });
        }

math_environment "math environment"
    = begin_env
        begin_group
        env:math_env_name
        end_group
        env_comment:sameline_comment?
        body:(
            !(
                    end_env
                        end_env:group
                        & { return compare_env({ content: [env] }, end_env); }
                )
                x:math_token { return x; }
        )*
        end_env
        begin_group
        math_env_name
        end_group {
            body = body.flatMap((x) => x);
            return createNode("mathenv", {
                env: env,
                content: env_comment ? [env_comment, ...body] : body,
            });
        }

// group that assumes you're in math mode.
math_group "math group"
    = begin_group x:(!end_group c:math_group_token { return c; })* end_group {
            return createNode("group", { content: x.flatMap((x) => x) });
        }

// A `$` inside a group can only start inline math if the group is actually in text mode
// (e.g. the argument of `\hbox{...}`), so treat it as inline math. The inline math must
// close inside the group; otherwise the `$` is just a string. Similarly, a parbreak
// is kept so that it isn't lost if the group is reparsed in text mode.
math_group_token "math group token"
    = math_shift eq:(!math_shift !end_group t:math_token { return t; })+ math_shift {
            return createNode("inlinemath", { content: eq.flatMap((x) => x) });
        }
    / parbreak
    / math_token

begin_display_math = escape "["

end_display_math = escape "]"

begin_inline_math = escape "("

end_inline_math = escape ")"

begin_env = escape "begin"

end_env = escape "end"

math_env_name
    = e:(
        "equation*"
        / "equation"
        // `alignat` must come before `align`, since `align` is a prefix of `alignat`
        / "alignat*"
        / "alignat"
        / "align*"
        / "align"
        / "gather*"
        / "gather"
        / "multline*"
        / "multline"
        / "flalign*"
        / "flalign"
        / "split"
        / "math"
        / "displaymath"
        / "eqnarray*"
        / "eqnarray"
    ) { return createNode("string", { content: e }); }

// FOR THE FOLLOWING ITEMS:
//
// Most of the time these are used as a match only. However, in the case
// of errors, we match them as strings. Therefore, it is useful to have the returned
// match be a string node.

// catcode 0
escape "escape" = "\\" { return createNode("string", { content: "\\" }); }

// catcode 1
begin_group = s:"{" { return createNode("string", { content: s }); }

// catcode 2
end_group = s:"}" { return createNode("string", { content: s }); }

// catcode 3
math_shift = s:"$" { return createNode("string", { content: s }); }

// catcode 4
alignment_tab = s:"&" { return createNode("string", { content: s }); }

// catcode 5 (linux, os x, windows)
// Note: PEG choice is ordered, so "\r\n" must be tried before "\r";
// otherwise a CRLF is read as two newlines (a paragraph break).
nl "newline"
    = "\r\n"
    / "\r"
    / "\n"

// catcode 6
macro_parameter = s:"#" { return createNode("string", { content: s }); }

// catcode 7
superscript = s:"^" { return createNode("string", { content: s }); }

// catcode 8
subscript = s:"_" { return createNode("string", { content: s }); }

// catcode 9
ignore = "\0"

// catcode 10
sp "whitespace" = [ \t]+ { return " "; }

// catcode 11
char "letter" = c:[a-zA-Z]

// catcode 12 (other)
num "digit" = n:[0-9]

// catcode 12
punctuation "punctuation"
    = p:[.,;:\-\*/()!?=+<>\[\]`'\"~] {
            return createNode("string", { content: p });
        }

// catcode 14, including the newline
comment_start = "%"

// A comment consumes any whitespace that comes before it.
// It can be the only thing on a line, or can come at the end of a line.
// A comment will consume the newline that follows it, unless that newline
// is part of a parbreak.
full_comment "full comment"
    = ownline_comment
    / sameline_comment

// A comment that appears on a line of its own
ownline_comment
    // `leading_sp` is whitespace that starts at the beginning fo a line.
    // A comment is `sameline` if it is on the same line as other content.
    // The existance of leading whitespace for a `sameline == false` comment
    // isn't important, but we record it anyways.
    //
    // We look for `(sp nl)?` at the start so that we eat excess whitespace that occurs before
    // a comment on a new line. Otherwise, the newline itself is counted as whitespace. For example:
    // ```x
    //    %comment```
    // would be parsed as "x, <whitespace (from the newline)>, comment". We don't want this. We want
    // to parse it as "x, comment".
    = (sp* nl)? leading_sp:leading_sp comment:comment {
            return createNode("comment", {
                ...comment,
                sameline: false,
                leadingWhitespace: leading_sp.length > 0,
            });
        }

// A comment that appears at the end of a line
sameline_comment
    = spaces:sp* x:comment {
            return createNode("comment", {
                ...x,
                sameline: true,
                leadingWhitespace: spaces.length > 0,
            });
        }

comment "comment"
    // A comment normally consumes the next newline and all leading whitespace.
    // The exception is if the next line consists solely of a comment. In that case,
    // consume the newline but leave the whitespace (`full_comment` will eat the
    // leading whitspace)
    = comment_start c:(!nl c:. { return c; })* &parbreak {
            return { content: c.join(""), suffixParbreak: true };
        } // parbreaks following a comment are preserved
    / comment_start
        c:(!nl c:. { return c; })*
        (nl sp* !comment_start / nl / EOF) { return { content: c.join("") }; } // if a comment is not followed by a parbreak, the newline is consumed

// Whitespace at the start of a line only
leading_sp = $(start_of_line sp*)

start_of_line
    = & {
            var loc = location();
            return loc.start.column === 1;
        }

EOF = !.

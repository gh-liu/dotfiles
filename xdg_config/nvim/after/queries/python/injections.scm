;; extends

((call
  function: (attribute) @func_call
  arguments: (argument_list
    .
    (string
      (string_content) @injection.content)))
  (#any-of? @func_call "conn.execute")
  (#set! injection.language "sql"))

; Before an ordinary statement, the comment is its sibling. At the start of
; an indented suite, the Python parser puts the comment outside the block.
(
  [
    (
      (comment) @injection.language
      .
      [
        (expression_statement
          [
            (string (string_content) @injection.content)
            (assignment right: (string (string_content) @injection.content))
          ])
        (return_statement (string (string_content) @injection.content))
      ]
    )
    (_
      (comment) @injection.language
      .
      (block
        .
        [
          (expression_statement
            [
              (string (string_content) @injection.content)
              (assignment right: (string (string_content) @injection.content))
            ])
          (return_statement (string (string_content) @injection.content))
        ]))
  ]
  (#lua-match? @injection.language "^%s*#%s*ft:%s*[a-zA-Z0-9_-]+%s*$")
  (#gsub! @injection.language "^%s*#%s*ft:%s*([a-zA-Z0-9_-]+)%s*$" "%1"))

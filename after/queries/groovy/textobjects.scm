; classes
(class_definition
  body: (closure) @class.inner) @class.outer

; functions/methods (with body)
(function_definition
  body: (closure) @function.inner) @function.outer

; function declarations (abstract, without body)
(function_declaration) @function.outer

; parameters
(parameter) @parameter.outer
(parameter
  name: (identifier) @parameter.inner)

(argument_list
  "," @parameter.outer
  .
  (_) @parameter.inner @parameter.outer)

(argument_list
  .
  (_) @parameter.inner @parameter.outer
  .
  ","? @parameter.outer)

; comments
[
  (comment)
  (groovy_doc)
] @comment.outer

; conditionals
(if_statement
  body: (_) @conditional.inner) @conditional.outer

(switch_statement
  body: (_) @conditional.inner) @conditional.outer

; loops
(for_loop
  body: (_) @loop.inner) @loop.outer

(for_in_loop
  body: (_) @loop.inner) @loop.outer

(while_loop
  body: (_) @loop.inner) @loop.outer

(do_while_loop
  body: (_) @loop.inner) @loop.outer

; function calls
(function_call) @call.outer

(function_call
  (argument_list) @call.inner)

; blocks
(closure) @block.outer

; return
(return) @return.outer

; numbers
(number_literal) @number.inner

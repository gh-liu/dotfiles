(class_definition
  name: (identifier) @class
  body: (block
    [
      (function_definition
        name: (identifier) @method)
      (decorated_definition
        definition: (function_definition
          name: (identifier) @method))
    ]))

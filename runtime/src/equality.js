import { Signal } from "@preact/signals";

// This file contains code to have value equality instead of reference equality.
// We use a `Symbol` to have a custom equality functions and then use these
// functions when comparing two values.
import { Captures, Equals } from "./symbols";

/* v8 ignore next 3 */
if (typeof Node === "undefined") {
  self.Node = class {};
}

// We use regular functions instead of arrow functions because they have
// binding (this, arguments, etc...).
Boolean.prototype[Equals] =
  Symbol.prototype[Equals] =
  Number.prototype[Equals] =
  String.prototype[Equals] =
    function (other) {
      return this.valueOf() === other;
    };

Date.prototype[Equals] = function (other) {
  return +this === +other;
};

// A function is equal to itself, and a closure the compiler made (see
// `capture` in memo.js) to one of the same place in the source whose
// captured bindings are equal.
Function.prototype[Equals] = function (other) {
  if (this === other) return true;

  const a = this[Captures];

  if (a === undefined) return false;

  const b = other == null ? undefined : other[Captures];

  if (b === undefined) return false;

  if (typeof a === "number" || typeof b === "number") return a === b;

  if (a[0] !== b[0] || a.length !== b.length) return false;

  for (let index = 1; index < a.length; index++) {
    if (!compare(a[index], b[index])) return false;
  }

  return true;
};

Node.prototype[Equals] = function (other) {
  return this === other;
};

// Search parameters need to be the same string to be equal.
URLSearchParams.prototype[Equals] = function (other) {
  if (other === null || other === undefined) {
    return false;
  }

  return this.toString() === other.toString();
};

// Sets need to have the same elements to be equal.
Set.prototype[Equals] = function (other) {
  if (other === null || other === undefined) {
    return false;
  }

  return compare(Array.from(this).sort(), Array.from(other).sort());
};

// Arrays need to have the same elements to be equal.
Array.prototype[Equals] = function (other) {
  if (other === null || other === undefined) {
    return false;
  }

  if (this.length !== other.length) {
    return false;
  }

  if (this.length == 0) {
    return true;
  }

  for (let index in this) {
    if (!compare(this[index], other[index])) {
      return false;
    }
  }

  return true;
};

// Form data need to have the same elements to be equal.
FormData.prototype[Equals] = function (other) {
  if (other === null || other === undefined) {
    return false;
  }

  const bKeys = Array.from(other.keys()).sort();
  const aKeys = Array.from(this.keys()).sort();

  if (compare(aKeys, bKeys)) {
    if (aKeys.length == 0) {
      return true;
    }

    for (let key of aKeys) {
      const bValue = Array.from(other.getAll(key).sort());
      const aValue = Array.from(this.getAll(key).sort());

      if (!compare(aValue, bValue)) {
        return false;
      }
    }

    return true;
  } else {
    return false;
  }
};

// Maps need to have the same keys and values to be equal.
Map.prototype[Equals] = function (other) {
  if (other === null || other === undefined) {
    return false;
  }

  const aKeys = Array.from(this.keys()).sort();
  const bKeys = Array.from(other.keys()).sort();

  if (compare(aKeys, bKeys)) {
    if (aKeys.length == 0) {
      return true;
    }

    for (let key of aKeys) {
      if (!compare(this.get(key), other.get(key))) {
        return false;
      }
    }

    return true;
  } else {
    return false;
  }
};

// If the object has a specific set of keys it's a Preact virtual DOM node.
export const isVnode = (object) =>
  object !== undefined &&
  object !== null &&
  typeof object == "object" &&
  "constructor" in object &&
  "props" in object &&
  "type" in object &&
  "ref" in object &&
  "key" in object &&
  "__" in object;

// A virtual node as this version of Preact makes it (see its `isValidElement`).
const isVirtualNode = (object) =>
  object !== null &&
  typeof object == "object" &&
  object.constructor === undefined &&
  "type" in object &&
  "props" in object &&
  "key" in object;

// This is the custom comparison function.
export const compare = (a, b) => {
  if (a === b) {
    return true;
  } else if ((a === undefined && b === undefined) || (a === null && b === null)) {
    return true;
  } else if (a != null && a != undefined && a[Equals]) {
    return a[Equals](b);
  } else if (b != null && b != undefined && b[Equals]) {
    return b[Equals](a);
  } else if (isVirtualNode(a) && isVirtualNode(b)) {
    // A virtual node is its type, key and properties (not the fields Preact
    // adds to the ones it renders).
    return (
      a.type === b.type &&
      a.key === b.key &&
      compareObjects(a.props, b.props)
    );
  } else if (isVnode(a) || isVnode(b) || a instanceof Signal || b instanceof Signal) {
    return a === b;
  } else {
    return compareObjects(a, b);
  }
};

// This is the custom comparison function for plain objects.
export const compareObjects = (a, b) => {
  if (a instanceof Object && b instanceof Object) {
    // A key with an undefined value is the same as a missing one.
    for (let key in a) {
      if (Object.hasOwn(a, key) && !compare(a[key], b[key])) return false;
    }

    for (let key in b) {
      if (Object.hasOwn(b, key) && !compare(a[key], b[key])) return false;
    }

    return true;
  } else {
    // We fall back to strict equality if there is something we don't know
    // how to compare.
    return a === b;
  }
};

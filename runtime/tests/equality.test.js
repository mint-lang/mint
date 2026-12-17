import { expect, test, describe } from "vitest";
import { compare, capture, instance } from "../index_testing";

test("comparing nulls", () => {
  expect(compare(null, null)).toBe(true);
  expect(compare(null, undefined)).toBe(false);
  expect(compare(undefined, "")).toBe(false);
});

test("comparing nodes", () => {
  expect(compare(document.body, document.body)).toBe(true);
  expect(compare(document.body, document.head)).toBe(false);
});

test("comparing same symbols", () => {
  expect(compare(Symbol("A"), Symbol("A"))).toBe(false);
});

test("comparing vnodes", () => {
  expect(
    compare(
      { props: {}, type: {}, ref: {}, key: {}, __: {} },
      { props: {}, type: {}, ref: {}, key: {}, __: {} },
    ),
  ).toBe(false);
});

test("comparing same arrays", () => {
  expect(["A"] == ["A"]).toBe(false);
  expect(compare(["A"], ["A"])).toBe(true);
});

test("comparing functions", () => {
  expect(
    compare(
      () => {},
      () => {},
    ),
  ).toBe(false);
});

test("comparing empty arrays", () => {
  expect([] == []).toBe(false);
  expect(compare([], [])).toBe(true);
});

test("comparing arrays with null", () => {
  expect(compare([], null)).toBe(false);
});

test("comparing arrays with undefined", () => {
  expect(compare([], undefined)).toBe(false);
});

test("comparing different length arrays", () => {
  expect(["A"] == ["A"]).toBe(false);
  expect(compare(["A", "B"], ["A"])).toBe(false);
});

test("comparing different arrays", () => {
  expect(compare(["A"], ["B"])).toBe(false);
});

test("comparing same dates", () => {
  expect(new Date() == new Date()).toBe(false);
  expect(compare(new Date(), new Date())).toBe(true);
});

test("comparing different dates", () => {
  expect(compare(new Date(2018, 1, 1), new Date(2018, 1, 2))).toBe(false);
});

test("comparing same strings", () => {
  expect(compare("A", "A")).toBe(true);
});

test("comparing same numbers", () => {
  expect(compare(0, 0.0)).toBe(true);
});

test("comparing booleans", () => {
  expect(compare(true, true)).toBe(true);
});

test("comparing objects", () => {
  expect(compare({ a: "a" }, { a: "a" })).toBe(true);
  expect(compare({ a: "a" }, { a: "b" })).toBe(false);
  expect(compare({ a: "a" }, { a: "a", b: "c" })).toBe(false);
});

describe("URLSearchParams", () => {
  test("false for null", () => {
    const a = new URLSearchParams("a=b&c=d");

    expect(compare(a, null)).toBe(false);
  });

  test("false for undefined", () => {
    const a = new URLSearchParams("a=b&c=d");

    expect(compare(a, undefined)).toBe(false);
  });

  test("same data are equal", () => {
    const a = new URLSearchParams("a=b&c=d");
    const b = new URLSearchParams("a=b&c=d");

    expect(compare(a, b)).toBe(true);
  });
});

describe("Map", () => {
  test("false for undefined", () => {
    const a = new Map();

    expect(compare(a, undefined)).toBe(false);
  });

  test("false for null", () => {
    const a = new Map();

    expect(compare(a, null)).toBe(false);
  });

  test("same data are equal", () => {
    const a = new Map([
      ["A", "B"],
      ["X", "Y"],
    ]);
    const b = new Map([
      ["A", "B"],
      ["X", "Y"],
    ]);

    expect(compare(a, b)).toBe(true);
  });

  test("same data with different order are equal", () => {
    const a = new Map([
      ["X", "Y"],
      ["A", "B"],
    ]);
    const b = new Map([
      ["A", "B"],
      ["X", "Y"],
    ]);

    expect(compare(a, b)).toBe(true);
  });

  test("empty maps are equal", () => {
    const a = new Map();
    const b = new Map();

    expect(compare(a, b)).toBe(true);
  });

  test("different data are not equal", () => {
    const a = new Map([
      ["A", "B"],
      ["X", "Z"],
    ]);
    const b = new Map([
      ["A", "B"],
      ["X", "Y"],
    ]);

    expect(compare(a, b)).toBe(false);
  });

  test("data with different number of keys are not equal", () => {
    const a = new Map([["A", "B"]]);
    const b = new Map([
      ["A", "B"],
      ["X", "Y"],
    ]);

    expect(compare(a, b)).toBe(false);
  });
});

describe("Set", () => {
  test("false for undefined", () => {
    const a = new Set([]);

    expect(compare(a, undefined)).toBe(false);
  });

  test("false for null", () => {
    const a = new Set([]);

    expect(compare(a, null)).toBe(false);
  });

  test("same data are equal", () => {
    const a = new Set(["A", "B", "B"]);
    const b = new Set(["A", "B", "B"]);

    expect(compare(a, b)).toBe(true);
  });

  test("same data not in order are equal", () => {
    const a = new Set(["B", "A", "A"]);
    const b = new Set(["A", "B", "B"]);

    expect(compare(a, b)).toBe(true);
  });

  test("different data does not equal", () => {
    const a = new Set(["B", "C", "A"]);
    const b = new Set(["A", "B", "B"]);

    expect(compare(a, b)).toBe(false);
  });
});

describe("FormData", () => {
  test("false for undefined", () => {
    const a = new FormData();

    expect(compare(a, undefined)).toBe(false);
  });

  test("false for null", () => {
    const a = new FormData();

    expect(compare(a, null)).toBe(false);
  });

  test("empty form data objects are equal", () => {
    expect(compare(new FormData(), new FormData())).toBe(true);
  });

  test("same data form data objects are equal", () => {
    const a = new FormData();
    a.append("a", "a");

    const b = new FormData();
    b.append("a", "a");

    expect(compare(a, b)).toBe(true);
  });

  test("different data objects are not equal", () => {
    const a = new FormData();
    a.append("a", "a");

    const b = new FormData();
    b.append("b", "a");

    expect(compare(a, b)).toBe(false);
  });

  test("different data objects are not equal", () => {
    const a = new FormData();
    a.append("a", "b");

    const b = new FormData();
    b.append("a", "a");

    expect(compare(a, b)).toBe(false);
  });

  test("same multiple data form data objects are equal", () => {
    const a = new FormData();
    a.append("a", "a");
    a.append("a", "b");

    const b = new FormData();
    b.append("a", "b");
    b.append("a", "a");

    expect(compare(a, b)).toBe(true);
  });

  test("same multiple data form data objects with different order are equal", () => {
    const a = new FormData();
    a.append("a", "b");
    a.append("x", "y");

    const b = new FormData();
    b.append("x", "y");
    b.append("a", "b");

    expect(compare(a, b)).toBe(true);
  });
});

test("comparing objects with an undefined value and without its key", () => {
  // A property set to undefined is the same as a missing one (as Preact
  // treats the properties of an element).
  expect(compare({ x: undefined }, {})).toBe(true);
  expect(compare({}, { x: undefined })).toBe(true);
  expect(compare({ x: 1 }, {})).toBe(false);
});

describe("functions with captures", () => {
  const f = () => {};
  const g = () => {};

  test("capture tags and returns the same function", () => {
    const fn = () => {};
    expect(capture(1, fn)).toBe(fn);
  });

  test("a function is equal to itself (even untagged)", () => {
    expect(compare(f, f)).toBe(true);
  });

  test("an untagged function is not equal to a tagged one", () => {
    const tagged = capture(1, () => {});
    expect(compare(() => {}, tagged)).toBe(false);
    expect(compare(tagged, () => {})).toBe(false);
  });

  test("bare ids", () => {
    expect(
      compare(
        capture(1, () => {}),
        capture(1, () => {}),
      ),
    ).toBe(true);
    expect(
      compare(
        capture(1, () => {}),
        capture(2, () => {}),
      ),
    ).toBe(false);
  });

  test("a bare id is not equal to an array tag of the same id", () => {
    expect(
      compare(
        capture(1, () => {}),
        capture([1, "a"], () => {}),
      ),
    ).toBe(false);
    expect(
      compare(
        capture([1, "a"], () => {}),
        capture(1, () => {}),
      ),
    ).toBe(false);
  });

  test("same id with deeply equal bindings", () => {
    expect(
      compare(
        capture([1, ["a", "b"], { x: 1 }], () => {}),
        capture([1, ["a", "b"], { x: 1 }], () => {}),
      ),
    ).toBe(true);
  });

  test("same id with a different binding", () => {
    expect(
      compare(
        capture([1, "a"], () => {}),
        capture([1, "b"], () => {}),
      ),
    ).toBe(false);
  });

  test("same id with a different number of bindings", () => {
    expect(
      compare(
        capture([1, "a"], () => {}),
        capture([1, "a", "b"], () => {}),
      ),
    ).toBe(false);
  });

  test("different ids with the same bindings", () => {
    expect(
      compare(
        capture([1, "a"], () => {}),
        capture([2, "a"], () => {}),
      ),
    ).toBe(false);
  });

  test("captured closures are compared recursively", () => {
    const inner = (binding) => capture([5, binding], () => {});

    expect(
      compare(
        capture([1, inner("a")], () => {}),
        capture([1, inner("a")], () => {}),
      ),
    ).toBe(true);

    expect(
      compare(
        capture([1, inner("a")], () => {}),
        capture([1, inner("b")], () => {}),
      ),
    ).toBe(false);

    expect(
      compare(
        capture([1, f], () => {}),
        capture([1, g], () => {}),
      ),
    ).toBe(false);
  });

  test("closures of different instances are not equal", () => {
    const a = instance({ value: 1 });
    const b = instance({ value: 1 });

    expect(
      compare(
        capture([1, a], () => {}),
        capture([1, a], () => {}),
      ),
    ).toBe(true);

    expect(
      compare(
        capture([1, a], () => {}),
        capture([1, b], () => {}),
      ),
    ).toBe(false);
  });

  test("comparing with null and undefined", () => {
    const tagged = capture([1, "a"], () => {});

    expect(compare(tagged, null)).toBe(false);
    expect(compare(tagged, undefined)).toBe(false);
    expect(compare(null, tagged)).toBe(false);
    expect(compare(undefined, tagged)).toBe(false);
    expect(
      compare(
        capture(1, () => {}),
        null,
      ),
    ).toBe(false);
  });
});

import { expect, test, describe } from "vitest";
import { Component, createElement, render } from "preact";
import { Cell, cells, capture, instance, useMemo } from "../index_testing";

describe("Cell", () => {
  const notifications = (cell) => {
    let count = 0;
    // `subscribe` calls the function once right away.
    cell.subscribe(() => count++);
    return () => count - 1;
  };

  test("setting an equal closure does not notify", () => {
    const cell = new Cell(capture([1, "a"], () => {}));
    const count = notifications(cell);

    cell.value = capture([1, "a"], () => {});
    expect(count()).toBe(0);
  });

  test("setting a different closure notifies", () => {
    const cell = new Cell(capture([1, "a"], () => {}));
    const count = notifications(cell);

    const next = capture([1, "b"], () => {});
    cell.value = next;

    expect(count()).toBe(1);
    expect(cell.value).toBe(next);
  });

  test("setting an equal value keeps the old one", () => {
    const old = ["a"];
    const cell = new Cell(old);

    cell.value = ["a"];
    expect(cell.value).toBe(old);
  });
});

test("cells are made once", () => {
  const owner = {};

  cells(owner, { a: true });
  const first = owner.a;
  cells(owner, { a: true });

  expect(first).toBeInstanceOf(Cell);
  expect(owner.a).toBe(first);
});

describe("shouldComponentUpdate", () => {
  const make = (props) => {
    const component = new Component(props);
    component.props = props;
    return component;
  };

  test("a new closure equal to the old one is not a difference", () => {
    const component = make({ onClick: capture([1, "a"], () => {}) });

    expect(
      component.shouldComponentUpdate(
        { onClick: capture([1, "a"], () => {}) },
        {},
      ),
    ).toBe(false);
  });

  test("a closure with different bindings is a difference", () => {
    const component = make({ onClick: capture([1, "a"], () => {}) });

    expect(
      component.shouldComponentUpdate(
        { onClick: capture([1, "b"], () => {}) },
        {},
      ),
    ).toBe(true);
  });

  test("a new untagged function is a difference", () => {
    const component = make({ onClick: () => {} });

    expect(component.shouldComponentUpdate({ onClick: () => {} }, {})).toBe(
      true,
    );
  });

  test("an added or removed property is a difference", () => {
    expect(make({ a: 1 }).shouldComponentUpdate({ a: 1, b: 2 }, {})).toBe(true);
    expect(make({ a: 1, b: 2 }).shouldComponentUpdate({ a: 1 }, {})).toBe(true);
  });

  test("__source is ignored", () => {
    expect(
      make({ a: 1, __source: 1 }).shouldComponentUpdate(
        { a: 1, __source: 2 },
        {},
      ),
    ).toBe(false);
  });

  test("a pending state change renders once", () => {
    const component = make({ a: 1 });

    component.setState({});

    expect(component.shouldComponentUpdate({ a: 1 }, {})).toBe(true);
    expect(component.shouldComponentUpdate({ a: 1 }, {})).toBe(false);
  });

  test("a non-empty next state renders", () => {
    expect(make({ a: 1 }).shouldComponentUpdate({ a: 1 }, { x: 1 })).toBe(true);
  });
});

describe("a shared component given closures of different instances", () => {
  // Like a menu which a store gives the closure of whichever instance opened
  // it last: the closures are of the same code and capture the instance they
  // were made in.
  const Menu = ({ onSelect }) =>
    createElement("button", { onClick: onSelect }, "select");

  const setup = () => {
    const root = document.createElement("div");
    const calls = [];

    const closure = (owner, name) =>
      capture([1, owner], () => calls.push(name));

    const show = (onSelect) => render(createElement(Menu, { onSelect }), root);
    const click = () => root.querySelector("button").click();

    return { calls, closure, show, click };
  };

  test("the closure of the other instance is used", () => {
    const { calls, closure, show, click } = setup();

    show(closure(instance({ label: "x" }), "x"));
    show(closure(instance({ label: "x" }), "y"));
    click();

    expect(calls).toEqual(["y"]);
  });

  test("an equal closure of the same instance does not render again", () => {
    const { calls, closure, show, click } = setup();
    const owner = instance({ label: "x" });

    show(closure(owner, "first"));
    show(closure(owner, "second"));
    click();

    // The menu kept the first closure: it was equal to the second.
    expect(calls).toEqual(["first"]);
  });
});

describe("a closure in a property default", () => {
  // The compiled output of `spec/compilers/property_with_function_default`:
  // `Test` has `property format : Function(String) = () : String { label }`.
  // The default is evaluated in the parameters, so it can't capture the
  // instance (declared in the body) and is not tagged.
  const Leaf = ({ a }) => {
    const b = useMemo(() => {
      const c = instance({ d: () => createElement("div", {}, [c.a.value()]) });
      return c;
    }, []);
    cells(b, { a: 0 });
    b.a.value = a;
    return b.d();
  };

  const Test = ({ e = "Joe", f = () => e }) => {
    const g = useMemo(() => {
      const h = instance({ i: () => createElement(Leaf, { a: h.f.value }) });
      return h;
    }, []);
    cells(g, { e: 0, f: 0 });
    g.e.value = e;
    g.f.value = f;
    return g.i();
  };

  test("sees the new value of the property it reads", () => {
    const root = document.createElement("div");

    render(createElement(Test, { e: "hello" }), root);
    expect(root.textContent).toBe("hello");

    render(createElement(Test, { e: "bye" }), root);
    expect(root.textContent).toBe("bye");
  });
});

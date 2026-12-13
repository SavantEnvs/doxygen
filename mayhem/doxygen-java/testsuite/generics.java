package org.example;
import java.util.*;
/** A generic container. @param <T> element type */
@Deprecated
public class Box<T extends Comparable<T>> implements Iterable<T> {
  /** items */ private final List<T> items = new ArrayList<>();
  /** Adds an item. @param t the item @return this */
  public Box<T> add(T t) { items.add(t); return this; }
  @Override public Iterator<T> iterator() { return items.iterator(); }
  /** Colors. */ public enum Color { RED, GREEN { void f() {} }, BLUE }
  /** Nested interface. */ interface Visitor<R> { R visit(T t); }
}

defmodule RegularPurchasesUi.MoneyTest do
  use ExUnit.Case, async: true

  alias RegularPurchasesUi.Money

  describe "parse/1 — the empty case S4 depends on" do
    test "an empty field is a missing price, not a zero" do
      assert Money.parse("") == {:ok, nil}
      assert Money.parse("   ") == {:ok, nil}
      assert Money.parse(nil) == {:ok, nil}
    end
  end

  describe "parse/1 — whole numbers" do
    test "digits alone are whole units" do
      assert Money.parse("12") == {:ok, 1200}
      assert Money.parse("0") == {:ok, 0}
      assert Money.parse("1234567") == {:ok, 123_456_700}
    end

    test "surrounding space and a currency sign are ignored" do
      assert Money.parse(" 12 ") == {:ok, 1200}
      assert Money.parse("$12") == {:ok, 1200}
      assert Money.parse("$ 1.234,56") == {:ok, 123_456}
    end
  end

  describe "parse/1 — the separator rule" do
    # One rule decides every case below: a final separator followed by one or
    # two digits is the decimal point; followed by exactly three it is a
    # thousands separator. Both '.' and ',' are accepted either way, because
    # an Argentine phone keyboard offers whichever it offers.

    test "a final separator with two digits is the decimal point" do
      assert Money.parse("12,50") == {:ok, 1250}
      assert Money.parse("12.50") == {:ok, 1250}
    end

    test "a final separator with one digit is the decimal point" do
      assert Money.parse("12,5") == {:ok, 1250}
      assert Money.parse("12.5") == {:ok, 1250}
      assert Money.parse("0.5") == {:ok, 50}
    end

    test "a final separator with three digits is a thousands separator" do
      assert Money.parse("12.500") == {:ok, 1_250_000}
      assert Money.parse("12,500") == {:ok, 1_250_000}
    end

    test "grouped thousands with a decimal part, in either convention" do
      assert Money.parse("1.234,56") == {:ok, 123_456}
      assert Money.parse("1,234.56") == {:ok, 123_456}
      assert Money.parse("1.234.567,89") == {:ok, 123_456_789}
    end

    test "grouped thousands with no decimal part" do
      assert Money.parse("1.234.567") == {:ok, 123_456_700}
    end
  end

  describe "parse/1 — what it refuses" do
    test "more than two decimals, because cents are the smallest unit" do
      assert Money.parse("12.5678") == :error
      assert Money.parse("1,2345") == :error
    end

    test "a negative amount, because a purchase never costs less than nothing" do
      assert Money.parse("-5") == :error
      assert Money.parse("-12,50") == :error
    end

    test "a trailing separator, which is a half-typed number" do
      assert Money.parse("12.") == :error
      assert Money.parse("12,") == :error
    end

    test "a whole part that is not grouped consistently" do
      # If a separator is acting as a thousands separator, the whole-number part
      # has to be grouped properly: 1-3 digits, then groups of exactly 3, all
      # with the same character. Otherwise the string is a typo, and guessing at
      # it is how a wrong price gets saved without complaint.
      assert Money.parse("1.2.3") == :error
      assert Money.parse("12.50.3") == :error
      assert Money.parse("1.23,45") == :error
      assert Money.parse("1234.567") == :error
      assert Money.parse("12.3456,78") == :error
    end

    test "three decimals after a separator that is not the grouping character" do
      # "1.234,567" groups with '.', so the ',' is the decimal point, and three
      # digits after a decimal point is one too many. Reading it as a thousands
      # separator instead would turn 1234.567 into 1,234,567.00.
      assert Money.parse("1.234,567") == :error
      assert Money.parse("1,234.567") == :error
    end

    test "anything that is not a number" do
      assert Money.parse("abc") == :error
      assert Money.parse("12abc") == :error
      assert Money.parse("1 2") == :error
      assert Money.parse("..") == :error
    end
  end

  describe "format/1" do
    test "a missing price is an empty field, so it round-trips to nil" do
      assert Money.format(nil) == ""
      assert Money.parse(Money.format(nil)) == {:ok, nil}
    end

    test "always two decimals, in the local convention" do
      assert Money.format(0) == "0,00"
      assert Money.format(5) == "0,05"
      assert Money.format(50) == "0,50"
      assert Money.format(1250) == "12,50"
    end

    test "thousands are grouped, because inflation makes the numbers long" do
      assert Money.format(123_456) == "1.234,56"
      assert Money.format(123_456_789) == "1.234.567,89"
      assert Money.format(100_000) == "1.000,00"
    end
  end

  describe "the round trip" do
    test "format then parse returns the same cents" do
      for cents <- [0, 1, 99, 100, 1250, 123_456, 123_456_789, 999_999_999] do
        assert Money.parse(Money.format(cents)) == {:ok, cents},
               "#{cents} did not survive format |> parse"
      end
    end
  end
end

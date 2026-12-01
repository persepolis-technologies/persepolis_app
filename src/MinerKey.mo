import Order "mo:core/Order";
import Text "mo:core/Text";

module {
  public type MinerKey = {
    btcAddress : Text;
    name : Text;
  };

  public func compare(a : MinerKey, b : MinerKey) : Order.Order {
    let byAddress = Text.compare(a.btcAddress, b.btcAddress);
    if (byAddress != #equal) byAddress else Text.compare(a.name, b.name);
  };
};

import Map "mo:core/Map";
import MinerKey "MinerKey";
import MinersMixin "mixins/Miners";
import Types "types";

actor {
  let miners : Map.Map<MinerKey.MinerKey, Types.Miner>;

  include MinersMixin(miners);
};

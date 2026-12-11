import { test } from "node:test";
import assert from "node:assert/strict";
import { parseCart, isCheckoutId, normalizeCpf } from "./license-cart.js";
test("A+A+B normalizes into two rows and three units",()=>{
  assert.deepEqual(parseCart([{tier_code:"SIBS_D0_LIMITED",quantity:1},{tier_code:"sibs_d0_limited",quantity:1},{tier_code:"SIBS_D0_UNLIMITED",quantity:1}]),[{tier_code:"SIBS_D0_LIMITED",quantity:2},{tier_code:"SIBS_D0_UNLIMITED",quantity:1}]);
});
test("invalid carts fail closed",()=>{
  for(const value of [null,[],[{}],[{tier_code:"SIBS_D0_LIMITED",quantity:0}],[{tier_code:"SIBS_D0_LIMITED",quantity:1.5}],[{tier_code:"SIBS_D0_LIMITED",quantity:"2"}],[{tier_code:"SIBS_D0_LIMITED",quantity:20},{tier_code:"SIBS_D0_UNLIMITED",quantity:1}],[{tier_code:"A,or",quantity:1}]]){
    assert.throws(()=>parseCart(value));
  }
});
test("idempotency IDs must be UUID v4",()=>{
  assert.equal(isCheckoutId("30000000-0000-4000-8000-000000000001"),true);
  assert.equal(isCheckoutId("not-a-uuid"),false);
});
test("CPF normalization checks both check digits",()=>{
  assert.equal(normalizeCpf("529.982.247-25"),"52998224725");
  assert.equal(normalizeCpf("52998224726"),null);
  assert.equal(normalizeCpf("11111111111"),null);
  assert.equal(normalizeCpf("abc52998224725"),null);
});

// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The files of the local image model, fetched from their publishers' own
// repositories at fixed revisions. These URLs, byte counts and hashes ship with
// the Companion; the browser supplies neither URLs nor file names, and no model
// ships in the app. Nothing is converted or re-hosted.
export const localImageSources=Object.freeze([
  {name:'Qwen-Image-Edit-2511',publisher:'Qwen (Alibaba Cloud)',license:'Apache 2.0',
    url:'https://huggingface.co/Qwen/Qwen-Image-Edit-2511',revision:'6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9'},
  {name:'Qwen-Image-Edit-2511 GGUF (Q4_K_M)',publisher:'Unsloth',license:'Apache 2.0',
    url:'https://huggingface.co/unsloth/Qwen-Image-Edit-2511-GGUF',revision:'52838251db242ddd8e8d0118de36c71006d7c397'},
  {name:'Qwen-Image-Edit-2511 Lightning (4 steps)',publisher:'lightx2v',license:'Apache 2.0',
    url:'https://huggingface.co/lightx2v/Qwen-Image-Edit-2511-Lightning',revision:'107d238d68b8387e32843d0b4a2e24ceb0d3ad86'}
].map(Object.freeze))
const file=(path,url,bytes,sha256)=>Object.freeze({path,url,bytes,sha256})
export const localImageAssets=Object.freeze([
  file('qwen/model_index.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/model_index.json',516,'5ba11ceee68457ad6a48b899b8c9493e347f4685e11e5eeca952a13f16549e35'),
  file('qwen/processor/added_tokens.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/processor/added_tokens.json',605,'58b54bbe36fc752f79a24a271ef66a0a0830054b4dfad94bde757d851968060b'),
  file('qwen/processor/chat_template.jinja','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/processor/chat_template.jinja',1017,'a0bc6f6fc7a29a80017a433e8f03a1cc1236e838a944a2d034295a60c4f2fddb'),
  file('qwen/processor/merges.txt','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/processor/merges.txt',1671853,'8831e4f1a044471340f7c0a83d7bd71306a5b867e95fd870f74d0c5308a904d5'),
  file('qwen/processor/preprocessor_config.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/processor/preprocessor_config.json',826,'e98b81513c5d03209ac71194b3cd5303b90956097ffdb9e2aa64d6d1a13ae74e'),
  file('qwen/processor/special_tokens_map.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/processor/special_tokens_map.json',613,'76862e765266b85aa9459767e33cbaf13970f327a0e88d1c65846c2ddd3a1ecd'),
  file('qwen/processor/tokenizer.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/processor/tokenizer.json',11421896,'9c5ae00e602b8860cbd784ba82a8aa14e8feecec692e7076590d014d7b7fdafa'),
  file('qwen/processor/tokenizer_config.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/processor/tokenizer_config.json',4727,'1b20115c83f30580a8c0fc330f47fad9222dccd4f739fe2d48e62ee93d28ac19'),
  file('qwen/processor/video_preprocessor_config.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/processor/video_preprocessor_config.json',910,'6763a66890170c801051d721ac1679339c2f1a4f4e31076bc58661756670c32f'),
  file('qwen/processor/vocab.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/processor/vocab.json',2776833,'ca10d7e9fb3ed18575dd1e277a2579c16d108e32f27439684afa0e10b1440910'),
  file('qwen/scheduler/scheduler_config.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/scheduler/scheduler_config.json',485,'7ee767e37bae4af31d4eb935e125bb20a2237eeecafd22af6610093865c6f587'),
  file('qwen/text_encoder/config.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/text_encoder/config.json',3146,'4a49f14a1594fd988ab301e491ac522cd9b0e8fd1c9232b806c54568f348c1fb'),
  file('qwen/text_encoder/generation_config.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/text_encoder/generation_config.json',244,'50867494bddf9ddc8e289e6214be5a2263e68f16c127a3652c6eb9f17990e5d9'),
  file('qwen/text_encoder/model-00001-of-00004.safetensors','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/text_encoder/model-00001-of-00004.safetensors',4968243304,'d725335e4ea2399be706469e4b8807716a8fa64bd03468252e9f7acf2415fee4'),
  file('qwen/text_encoder/model-00002-of-00004.safetensors','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/text_encoder/model-00002-of-00004.safetensors',4991495816,'b1830db6908dcc76df3a71492acbcf2b8cac130114cf1f3c2d9edae8de8c6de3'),
  file('qwen/text_encoder/model-00003-of-00004.safetensors','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/text_encoder/model-00003-of-00004.safetensors',4932751040,'09c1807c6d00d7cab94f7db39d4c02ebb8537225ccde383861ac48db97945aa6'),
  file('qwen/text_encoder/model-00004-of-00004.safetensors','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/text_encoder/model-00004-of-00004.safetensors',1691924384,'5dd068336d14d45ffb43cef374d286cc6ba9d8741b028f90a7d040d847961f4a'),
  file('qwen/text_encoder/model.safetensors.index.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/text_encoder/model.safetensors.index.json',57655,'4be35310ddc165e46e88de4c3fec8c1210014b0b8717f4544d82cc740814ae0c'),
  file('qwen/tokenizer/added_tokens.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/tokenizer/added_tokens.json',605,'58b54bbe36fc752f79a24a271ef66a0a0830054b4dfad94bde757d851968060b'),
  file('qwen/tokenizer/chat_template.jinja','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/tokenizer/chat_template.jinja',2427,'44d5f08f3f72b837eaad09f13a54c1f9f4eb58d75240334548b7fd52a5437fa5'),
  file('qwen/tokenizer/merges.txt','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/tokenizer/merges.txt',1671853,'8831e4f1a044471340f7c0a83d7bd71306a5b867e95fd870f74d0c5308a904d5'),
  file('qwen/tokenizer/special_tokens_map.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/tokenizer/special_tokens_map.json',613,'76862e765266b85aa9459767e33cbaf13970f327a0e88d1c65846c2ddd3a1ecd'),
  file('qwen/tokenizer/tokenizer_config.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/tokenizer/tokenizer_config.json',4686,'0a04a9d7d4a62b28482bdfe726c122756de85714fb64166ace92ae75b8f57614'),
  file('qwen/tokenizer/vocab.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/tokenizer/vocab.json',3383407,'87a257b04b17642a0688c98cd1df89c398bda4fee532d6f88b38a659ecb4ac8d'),
  file('qwen/transformer/config.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/transformer/config.json',362,'43c02875ed3e0d4c1b3a1007b34505d0bd2c1607fc90b2107c5e39c53d187113'),
  file('qwen/vae/config.json','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/vae/config.json',730,'c448160dba5ce79c965cb075ee02e18d1c42eb6424f787e5869790d577b56a65'),
  file('qwen/vae/diffusion_pytorch_model.safetensors','https://huggingface.co/Qwen/Qwen-Image-Edit-2511/resolve/6f3ccc0b56e431dc6a0c2b2039706d7d26f22cb9/vae/diffusion_pytorch_model.safetensors',253806966,'0c8bc8b758c649abef9ea407b95408389a3b2f610d0d10fcb054fe171d0a8344'),
  file('qwen-image-edit-2511-Q4_K_M.gguf','https://huggingface.co/unsloth/Qwen-Image-Edit-2511-GGUF/resolve/52838251db242ddd8e8d0118de36c71006d7c397/qwen-image-edit-2511-Q4_K_M.gguf',12842830432,'07951f61941a81e236cbd4a9b6f250d49626b3ba518f260135bf2e01a87cf1c8'),
  file('Qwen-Image-Edit-2511-Lightning-4steps-V1.0-bf16.safetensors','https://huggingface.co/lightx2v/Qwen-Image-Edit-2511-Lightning/resolve/107d238d68b8387e32843d0b4a2e24ceb0d3ad86/Qwen-Image-Edit-2511-Lightning-4steps-V1.0-bf16.safetensors',849608296,'22226e8d05d354bb356627d428809f5afd7819399b077238a2b70a82883a904f'),
])
export const localImageBytes=30551666247

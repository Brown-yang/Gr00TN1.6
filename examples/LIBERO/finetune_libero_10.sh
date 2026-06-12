set -x -e

export NUM_GPUS=1

torchrun --nproc_per_node=$NUM_GPUS --master_port=29500 \
    gr00t/experiment/launch_finetune.py \
    --base-model-path /mydata/models/Gr00tN1.6 \
    --dataset-path /mydata/LIBERO/libero_10_no_noops_1.0.0_lerobot/ \
    --embodiment-tag LIBERO_PANDA \
    --num-gpus $NUM_GPUS \
    --output-dir /tmp/libero_10 \
    --save-steps 1000 \
    --save-total-limit 5 \
    --max-steps 20000 \
    --warmup-ratio 0.05 \
    --weight-decay 1e-5 \
    --learning-rate 1e-4 \
    --use-wandb \
    --global-batch-size 64 \
    --gradient-accumulation-steps 1 \
    --color-jitter-params brightness 0.3 contrast 0.4 saturation 0.5 hue 0.08 \
    --dataloader-num-workers 1 \
    --state-dropout-prob 0.8

#! /usr/bin/env bash

docker build -t ardupilot/ardupilot-dev-base -f ardupilot_dev_docker/docker/Dockerfile_dev-base .
docker build -t ardupilot-sitl -f ardupilot-sitl-docker/Dockerfile .
docker build -t gazebo-harmonic -f gazebo/Dockerfile-gazebo-harmonic .
docker build -t ardupilot-gazebo -f gazebo/Dockerfile-ardupilot-gazebo .

